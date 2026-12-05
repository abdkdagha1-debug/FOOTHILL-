import { Controller } from "@hotwired/stimulus";
import * as d3 from "d3";
import {
  CHART_TOOLTIP_CLASSES,
  CHART_TOOLTIP_CONTEXT_CLASSES,
  CHART_TOOLTIP_VALUE_CLASSES,
} from "utils/chart_tooltip";

// Zakat timeline: net zakatable wealth, the historical nisab and any selected
// categories. Values are computed server-side; null values (unselected or
// unknown days) are drawn as gaps, never as zero. Hawl events are marked on
// the axis. Selecting a day (click, or Enter after moving with the arrow
// keys) opens that day's calculation details in the drawer.
export default class extends Controller {
  static values = {
    data: Object,
    labels: Object,
    locale: String,
    breakdownUrl: String,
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
    const margin = { top: 12, right: 12, bottom: 28, left: 12 };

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

    // Event markers are drawn before the lines so the lines stay readable.
    for (const event of this.dataValue.events || []) {
      const x = this._x(new Date(`${event.date}T00:00:00`));
      svg
        .append("line")
        .attr("x1", x)
        .attr("x2", x)
        .attr("y1", margin.top)
        .attr("y2", height - margin.bottom)
        .attr("stroke", "var(--color-gray-300)")
        .attr("stroke-dasharray", event.type === "anniversary" ? "0" : "3, 3");
      svg
        .append("circle")
        .attr("cx", x)
        .attr("cy", height - margin.bottom)
        .attr("r", 4)
        .attr(
          "fill",
          event.type === "anniversary"
            ? "var(--color-warning)"
            : "var(--color-gray-400)",
        );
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

    const frame = document.getElementById("drawer");
    const url = `${this.breakdownUrlValue}?date=${encodeURIComponent(point.date)}`;
    if (frame) frame.src = url;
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
