class ZakatController < ApplicationController
  include ZakatLocalizable

  before_action :set_report

  def show
    @filter = Zakat::Timeline::Filter.from_params(params, as_of: @report.as_of)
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

    def breakdown_date
      date = Zakat::Timeline::Filter.parse_date(params[:date])
      # Opened from the page, the breakdown explains the headline figure: the
      # anniversary that made Zakat due, or today's estimate.
      return @report.due_anniversary&.anniversary_on || @report.as_of if date.nil?
      return @report.as_of if date > @report.as_of

      date
    end
end
