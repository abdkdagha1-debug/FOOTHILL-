class ZakatController < ApplicationController
  include ZakatLocalizable

  before_action :set_report

  def show
    # The card's year picker sends period=hawl-<start>; its arrows and the
    # chart's "This hawl" send period=hawl with hawl=<start>.
    # A year with no completed hawl is picked as period=year-<year>.
    picked = params[:period].to_s[/\Ahawl-(\d{4}-\d{2}-\d{2})\z/, 1]
    @gap_year = params[:period].to_s[/\Ayear-(\d{4})\z/, 1]&.to_i
    @hawl = @report.hawl_starting(Zakat::Timeline::Filter.parse_date(picked || params[:hawl])) || @report.headline_hawl unless @gap_year
    @hawl_view = (picked.present? || params[:period] == "hawl") && @hawl.present?
    @filter = if @hawl_view then hawl_filter
    elsif @gap_year then Zakat::Timeline::Filter.from_params({ period: @gap_year.to_s }, as_of: @report.as_of)
    else Zakat::Timeline::Filter.from_params(params, as_of: @report.as_of)
    end
    @timeline = @report.timeline(@filter)
    Zakat::RecordAnniversariesJob.perform_later(Current.user) if @report.accounts?
  end

  # "How was this calculated?" for one date: today by default, or a day
  # picked on the chart.
  def breakdown
    @date = breakdown_date
    @day = @report.calculator.day_on(@date)
    @items = @report.items_on(@date)
    @breakdown = Zakat::Breakdown.new(@items)
  end

  private
    def set_report
      @report = Current.user.zakat_report
    end

    # The chart for one hawl: exactly from its start to its anniversary, however
    # long that is.
    def hawl_filter
      Zakat::Timeline::Filter.from_params(
        { period: "custom", start_date: @hawl.started_on.iso8601, end_date: @hawl.ends_on.iso8601,
          categories: params[:categories] },
        as_of: @report.as_of
      )
    end

    def breakdown_date
      date = Zakat::Timeline::Filter.parse_date(params[:date])
      # Opened from the page, the breakdown explains the headline figure: the
      # anniversary that made Zakat due, or today's estimate.
      return @report.due_anniversary&.anniversary_on || @report.as_of if date.nil?
      return @report.as_of if date > @report.as_of

      date
    end
end
