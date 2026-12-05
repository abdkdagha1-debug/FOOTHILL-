# What the Zakat chart and its table show for a filter. It only selects from
# the calculator's days; hawl, nisab crossings and amounts due are computed
# over the full history before any filter applies, so a short range or a
# coarse resolution cannot hide an event from the calculation.
class Zakat::Timeline
  MAX_DAILY_POINTS = 400

  class Filter
    PERIODS = %w[last_12_months custom selection].freeze

    attr_reader :period, :start_date, :end_date, :months, :years, :categories

    # `period` is either a preset (last_12_months) or a calendar year ("2025"),
    # as the page's period picker sends it.
    def self.from_params(params, as_of: Date.current)
      period = params[:period].presence
      years = Array(params[:years])
      if period.to_s.match?(/\A\d{4}\z/)
        years = [ period ]
        period = "selection"
      end

      new(
        period: period,
        start_date: parse_date(params[:start_date]),
        end_date: parse_date(params[:end_date]),
        months: Array(params[:months]).filter_map { |month| parse_month(month) },
        years: years.filter_map { |year| year.to_s[/\A\d{4}\z/]&.to_i },
        categories: Array(params[:categories]).map(&:to_s) & Zakat::Rules::CHART_CATEGORIES,
        as_of: as_of
      )
    end

    def self.parse_date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      nil
    end

    def self.parse_month(value)
      Date.strptime(value.to_s, "%Y-%m")
    rescue Date::Error
      nil
    end

    def initialize(period:, start_date:, end_date:, months:, years:, categories:, as_of:)
      @as_of = as_of
      @months = months.uniq.sort
      @years = years.uniq.sort
      @categories = categories
      @period = if @months.any? || @years.any? then "selection"
      elsif period == "custom" && start_date && end_date then "custom"
      else "last_12_months"
      end
      @start_date, @end_date = case @period
      when "custom" then [ start_date, end_date ].minmax.then { |from, to| [ from, [ to, as_of ].min ] }
      when "selection" then selection_bounds
      else [ as_of - 12.months + 1.day, as_of ]
      end
    end

    def selected?(date)
      return date.between?(start_date, end_date) unless period == "selection"

      years.include?(date.year) || months.any? { |month| month.year == date.year && month.month == date.month }
    end

    # The period picker's key for this filter.
    def picker_key
      period == "selection" && years.one? && months.empty? ? years.first.to_s : "last_12_months"
    end

    def to_params
      { period: period, start_date: (start_date if period == "custom"), end_date: (end_date if period == "custom"),
        months: months.map { |month| month.strftime("%Y-%m") }, years: years, categories: categories }.compact_blank
    end

    private
      def selection_bounds
        starts = months + years.map { |year| Date.new(year, 1, 1) }
        ends = months.map(&:end_of_month) + years.map { |year| Date.new(year, 12, 31) }
        [ starts.min, [ ends.max, @as_of ].min ]
      end
  end

  Point = Data.define(:date, :selected, :known, :cash, :net, :nisab, :categories)

  attr_reader :report, :filter

  def initialize(report:, filter:)
    @report = report
    @filter = filter
  end

  def points
    @points ||= dates.map { |date| point_for(date) }
  end

  def events
    @events ||= report.calculator.events.select { |event| event.date.between?(filter.start_date, filter.end_date) && filter.selected?(event.date) }
  end

  def anniversaries
    report.calculator.anniversaries.select { |anniversary| anniversary.anniversary_on.between?(filter.start_date, filter.end_date) }
  end

  def resolution
    span = (filter.end_date - filter.start_date).to_i + 1
    span > MAX_DAILY_POINTS ? :weekly : :daily
  end

  # Chart payload. Unselected or unknown days are nulls, which the chart draws
  # as gaps; event days are always kept as points whatever the resolution.
  def chart_data
    {
      currency: report.currency,
      series: series_keys.map { |key| { key: key, color: series_color(key), dashed: key == "nisab" } },
      points: points.map do |point|
        {
          date: point.date.iso8601,
          date_formatted: I18n.l(point.date, format: :long),
          known: point.known,
          values: series_keys.index_with { |key| serialize(point_value(point, key)) }
        }
      end,
      events: hawl_markers
    }
  end

  # Where each hawl starts (its nisab crossing, or the anniversary it follows)
  # and where each completed hawl ends, within the shown range.
  def hawl_markers
    markers = report.hawls.flat_map do |hawl|
      [ [ hawl.started_on, "hawl_start" ], ([ hawl.ends_on, "hawl_end" ] if hawl.completed) ].compact
    end
    markers.select { |date, _| date.between?(filter.start_date, filter.end_date) && filter.selected?(date) }
           .map { |date, type| { date: date.iso8601, type: type, date_formatted: I18n.l(date, format: :long) } }
  end

  def series_keys
    %w[net nisab] + filter.categories
  end

  # Categories take the colour of the account type they come from, as the
  # balance sheet's groups do; the two reference lines use semantic tokens.
  SERIES_COLORS = {
    "net" => "var(--color-success)",
    "nisab" => "var(--color-warning)",
    "cash" => Depository.color,
    "trade_investments" => Investment.color,
    "trade_property" => Property.color,
    "precious_metals" => OtherAsset.color,
    "receivables" => OtherAsset.color,
    "crypto" => Crypto.color,
    "credit_cards" => CreditCard.color,
    "loans" => Loan.color,
    "other_liabilities" => OtherLiability.color
  }.freeze

  def series_color(key)
    SERIES_COLORS.fetch(key, "var(--color-gray-400)")
  end

  # Month-end rows for the accessible table equivalent of the chart.
  def table_rows
    points.select(&:selected).group_by { |point| point.date.beginning_of_month }.map { |_, month_points| month_points.max_by(&:date) }
  end

  private
    def dates
      return [] if report.calculator.days.empty?

      first = [ filter.start_date, report.calculator.days.first.date ].max
      range = (first..filter.end_date)
      return range.to_a if resolution == :daily

      event_dates = report.calculator.events.map(&:date).to_set
      range.select { |date| date.wday == 0 || date == filter.end_date || event_dates.include?(date) }
    end

    def point_for(date)
      day = report.calculator.day_on(date)
      selected = filter.selected?(date)
      known = selected && day.present? && day.known?
      # A category is plotted wherever its own accounts are complete, so one
      # account missing data leaves a gap in its line and in net wealth only.
      categories = if selected && day
        Zakat::Rules::CHART_CATEGORIES.index_with { |category| day.by_category[category].to_d }.except(*day.missing_categories)
      else
        {}
      end
      Point.new(
        date: date, selected: selected, known: known,
        cash: categories["cash"],
        net: known ? day.net : nil,
        nisab: selected && day&.nisab ? day.nisab : nil,
        categories: categories
      )
    end

    def point_value(point, key)
      case key
      when "net" then point.net
      when "nisab" then point.nisab
      when "cash" then point.cash
      else point.categories[key]
      end
    end

    def serialize(value)
      value&.to_d&.round(2)&.to_f
    end
end
