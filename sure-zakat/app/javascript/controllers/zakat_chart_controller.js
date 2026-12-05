import { Controller } from "@hotwired/stimulus";
import * as d3 from "d3";
import {
  CHART_TOOLTIP_CLASSES,
  CHART_TOOLTIP_CONTEXT_CLASSES,
  CHART_TOOLTIP_VALUE_CLASSES,
} from "utils/chart_tooltip";

// Zakat timeline: net zakatable wealth, the historical nisab and any selected
// categories. Values are computed server-side; null values (unselected or
// unknown days) are drawn as gaps, never as zero. Each hawl's start and end
// are marked with a labelled line and a dot where it meets net wealth. Selecting a day (click, or Enter after moving with the arrow
// keys) opens that day's calculation details page.
export default class extends Controller {
  static values = {
    data: Object,
    labels: Object,
    locale: String,
    breakdownUrl: String,
  };

  static MARKER_COLORS = {
    hawl_start: "var(--color-info)",
    hawl_end: "var(--color-destructive)",
  };

  _resizeObserver = null;
  _focusIndex = null;

  connect() {
    this.element.tabIndex = 0;
    this._install();
    this.element.addEventListener("keydown", this._onKeydown);
    this._resizeObserver = new ResizeObserver(() => this._reinstall());
    this._resizeObserver.observe(this.element);
  }

  disconnect() {
    this.element.removeEventListener("keydown", this._onKeydown);
    this._resizeObserver?.disconnect();
    this._teardown();
  }

  _reinstall = () => {
    this._teardown();
    this._install();
  };

  _teardown() {
    d3.select(this.element).selectAll("*").remove();
    this._tooltip?.remove();
    this._tooltip = null;
  }

  get _points() {
    return (this.dataValue.points || []).map((point) => ({
      ...point,
      dateObj: new Date(`${point.date}T00:00:00`),
    }));
  }

  _install() {
    const points = this._points;
    const series = this.dataValue.series || [];
    if (points.length === 0) return;

    const width = this.element.clientWidth;
    const height = this.element.clientHeight;
    const events = this.dataValue.events || [];
    const margin = {
      top: events.length ? 40 : 12,
      right: 12,
      bottom: 28,
      left: 12,
    };

    const values = points.flatMap((point) =>
      series.map((s) => point.values[s.key]).filter((v) => v !== null),
    );
    const yMin = Math.min(0, d3.min(values) ?? 0);
    const yMax = d3.max(values) ?? 1;

    this._x = d3
      .scaleTime()
      .domain(d3.extent(points, (p) => p.dateObj))
      .range([margin.left, width - margin.right]);
    this._y = d3
      .scaleLinear()
      .domain([yMin, yMax === yMin ? yMin + 1 : yMax])
      .nice()
      .range([height - margin.bottom, margin.top]);

    const svg = d3
      .select(this.element)
      .append("svg")
      .attr("width", width)
      .attr("height", height)
      .attr("aria-hidden", "true");
    this._svg = svg;

    svg
      .append("g")
      .attr("transform", `translate(0,${height - margin.bottom})`)
      .call(
        d3
          .axisBottom(this._x)
          .ticks(Math.max(2, Math.floor(width / 120)))
          .tickFormat((date) =>
            date.toLocaleDateString(
              this.localeValue || undefined,
              date.getMonth() === 0 ? { year: "numeric" } : { month: "short" },
            ),
          )
          .tickSizeOuter(0),
      )
      .call((g) => g.select(".domain").attr("stroke", "var(--color-gray-300)"))
      .call((g) =>
        g
          .selectAll("text")
          .attr("class", "fill-current text-secondary text-xs"),
      );

    // Marker lines go under the series so the lines stay readable; their dots
    // and labels go on top.
    const markers = events.map((event) => this._marker(event, points));
    for (const marker of markers) {
      svg
        .append("line")
        .attr("x1", marker.x)
        .attr("x2", marker.x)
        .attr("y1", margin.top - 4)
        .attr("y2", height - margin.bottom)
        .attr("stroke", marker.color)
        .attr("stroke-width", 1.5)
        .attr("stroke-dasharray", "4, 3");
    }

    for (const s of series) {
      const line = d3
        .line()
        .defined((p) => p.values[s.key] !== null)
        .x((p) => this._x(p.dateObj))
        .y((p) => this._y(p.values[s.key]));
      svg
        .append("path")
        .datum(points)
        .attr("fill", "none")
        .attr("stroke", s.color)
        .attr("stroke-width", 2)
        .attr("stroke-dasharray", s.dashed ? "5, 4" : null)
        .attr("stroke-linejoin", "round")
        .attr("d", line);
    }

    // An end shares its day with the next hawl's start: draw it last and
    // larger, so both dots show.
    const byEndLast = [...markers].sort(
      (a, b) => (a.type === "hawl_end") - (b.type === "hawl_end"),
    );
    for (const marker of byEndLast) {
      if (marker.y !== null) {
        svg
          .append("circle")
          .attr("cx", marker.x)
          .attr("cy", marker.y)
          .attr("r", marker.type === "hawl_end" ? 5 : 8)
          .attr("fill", marker.color)
          .attr("stroke", "var(--color-white)")
          .attr("stroke-width", 2);
      }
      this._label(svg, marker, width);
    }

    this._guide = svg
      .append("line")
      .attr("y1", margin.top)
      .attr("y2", height - margin.bottom)
      .attr("stroke", "currentColor")
      .attr("stroke-opacity", 0.4)
      .style("display", "none");

    svg
      .append("rect")
      .attr("width", width)
      .attr("height", height)
      .attr("fill", "transparent")
      .style("cursor", "pointer")
      .on("mousemove", (event) =>
        this._showAt(this._indexAt(d3.pointer(event)[0])),
      )
      .on("mouseleave", () => this._hide())
      .on("click", (event) => this._open(this._indexAt(d3.pointer(event)[0])));
  }

  // The label sits beside its line, on whichever side it fits, and drops the
  // date when neither side is wide enough. An end and the next hawl's start
  // share a day, so starts go on the second row.
  _label(svg, marker, width) {
    const rtl = getComputedStyle(this.element).direction === "rtl";
    const name = this.labelsValue.events?.[marker.type] || "";
    const text = svg
      .append("text")
      .attr("y", marker.type === "hawl_start" ? 30 : 14)
      .attr("fill", marker.color)
      .attr("class", "text-xs font-medium")
      .text(`${name} · ${this._shortDate(marker.date)}`);
    let length = text.node().getComputedTextLength();
    if (length + 8 > Math.max(marker.x, width - marker.x)) {
      text.text(name);
      length = text.node().getComputedTextLength();
    }
    const toRight = marker.x + 6 + length <= width - 2;
    // In right-to-left text, "start" is the right-hand edge.
    text
      .attr("x", toRight ? marker.x + 6 : marker.x - 6)
      .attr("text-anchor", toRight !== rtl ? "start" : "end");
  }

  _marker(event, points) {
    const date = new Date(`${event.date}T00:00:00`);
    const point = points[d3.bisector((p) => p.dateObj).center(points, date)];
    const value = point?.values.net ?? null;
    return {
      type: event.type,
      date,
      x: this._x(date),
      y: value === null ? null : this._y(value),
      color:
        this.constructor.MARKER_COLORS[event.type] || "var(--color-gray-400)",
    };
  }

  _shortDate(date) {
    return date.toLocaleDateString(this.localeValue || undefined, {
      day: "numeric",
      month: "short",
      year: "numeric",
    });
  }

  _indexAt(x) {
    const date = this._x.invert(x);
    const bisect = d3.bisector((p) => p.dateObj).center;
    return bisect(this._points, date);
  }

  _showAt(index) {
    const point = this._points[index];
    if (!point) return;

    this._focusIndex = index;
    const x = this._x(point.dateObj);
    this._guide.attr("x1", x).attr("x2", x).style("display", null);

    if (!this._tooltip) {
      this._tooltip = d3
        .select(document.body)
        .append("div")
        .attr("class", CHART_TOOLTIP_CLASSES)
        .attr("role", "status");
    }

    const labels = this.labelsValue;
    const rows = (this.dataValue.series || [])
      .map((s) => {
        const value = point.values[s.key];
        const text = value === null ? labels.unknown : this._format(value);
        return `<div class="flex items-center gap-2"><span class="inline-block h-2 w-2 rounded-full" style="background-color:${s.color}"></span><span class="${CHART_TOOLTIP_CONTEXT_CLASSES}">${labels[s.key] || s.key}</span><span class="${CHART_TOOLTIP_VALUE_CLASSES}" dir="ltr">${text}</span></div>`;
      })
      .join("");

    this._tooltip.html(
      `<div class="${CHART_TOOLTIP_CONTEXT_CLASSES}">${point.date_formatted}</div>${rows}`,
    );

    const rect = this.element.getBoundingClientRect();
    const left = rect.left + window.scrollX + x + 12;
    this._tooltip
      .style(
        "left",
        `${Math.min(left, window.scrollX + window.innerWidth - 260)}px`,
      )
      .style("top", `${rect.top + window.scrollY + 8}px`)
      .style("display", null);
  }

  _hide() {
    this._guide?.style("display", "none");
    this._tooltip?.style("display", "none");
  }

  _open(index) {
    const point = this._points[index];
    if (!point || !this.breakdownUrlValue) return;

    Turbo.visit(
      `${this.breakdownUrlValue}?date=${encodeURIComponent(point.date)}`,
    );
  }

  _onKeydown = (event) => {
    const count = this._points.length;
    if (count === 0) return;

    const current = this._focusIndex ?? count - 1;
    if (event.key === "ArrowLeft" || event.key === "ArrowRight") {
      event.preventDefault();
      const step = event.key === "ArrowRight" ? 1 : -1;
      this._showAt(Math.min(count - 1, Math.max(0, current + step)));
    } else if (event.key === "Enter") {
      event.preventDefault();
      this._open(current);
    } else if (event.key === "Escape") {
      this._hide();
    }
  };

  _format(value) {
    return new Intl.NumberFormat(this.localeValue || undefined, {
      style: "currency",
      currency: this.dataValue.currency || "USD",
      maximumFractionDigits: 0,
    }).format(value);
  }
}
