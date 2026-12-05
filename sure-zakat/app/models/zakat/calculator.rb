# Evaluates every day of a family's history and tracks the hawl under the
# Hanafi rule:
#
# * A hawl starts on the first day net eligible wealth is at or above that
#   day's nisab (85 g of 24K gold at that day's price).
# * Falling below nisab during the year does not interrupt it while some
#   zakatable wealth remains; losing all of it does.
# * On the anniversary (one year later in the tabular Hijri calendar), Zakat is
#   due on the full net eligible wealth if it is still at or above nisab, and
#   a new hawl starts that day. Below nisab, nothing is due and a new hawl
#   starts when nisab is reached again.
#
# A day with a missing exchange rate, gold quote or liability schedule is a
# gap. A gap is never read as zero wealth: it can neither start nor break a
# hawl, and an anniversary that lands on one is reported as insufficient data.
class Zakat::Calculator
  Day = Data.define(:date, :gross_assets, :deductions, :net, :nisab, :by_category, :missing_categories, :review) do
    def known? = missing_categories.empty? && !nisab.nil?
    def at_or_above_nisab? = known? && net >= nisab
  end

  Event = Data.define(:type, :date, :details)
  Anniversary = Data.define(:hawl_started_on, :anniversary_on, :status, :net, :nisab, :zakat_due)

  attr_reader :ledger, :rules, :known_hawl_started_on, :calendar

  delegate :rate, to: :calendar

  # cache_key fingerprints everything the daily history is computed from;
  # with one, the history is reused across requests until that data changes.
  def initialize(ledger:, known_hawl_started_on: nil, cache_key: nil, calendar: Zakat::HawlCalendar.for(nil))
    @ledger = ledger
    @calendar = calendar
    @rules = Zakat::Rules.new(ledger, calendar: calendar)
    @known_hawl_started_on = known_hawl_started_on
    @cache_key = cache_key
  end

  def days
    @days ||= @cache_key ? self.class.cached_days(@cache_key) { build_days } : build_days
  end

  # Recent histories kept in this process, least recently used dropped
  # first. The days are immutable, so requests can share them.
  DAYS_CACHE_SIZE = 32
  @days_cache = {}
  @days_cache_lock = Mutex.new

  def self.cached_days(key)
    @days_cache_lock.synchronize do
      days = @days_cache.delete(key)
      return @days_cache[key] = days if days
    end

    days = yield.freeze
    @days_cache_lock.synchronize do
      @days_cache[key] = days
      @days_cache.shift while @days_cache.size > DAYS_CACHE_SIZE
    end
    days
  end

  def day_on(date)
    days_by_date[date]
  end

  def events
    run_hawl unless @events
    @events
  end

  def anniversaries
    run_hawl unless @anniversaries
    @anniversaries
  end

  # Open hawl at the end of the history, if any.
  def current_hawl_started_on
    run_hawl unless defined?(@current_hawl_started_on)
    @current_hawl_started_on
  end

  def next_anniversary_on
    current_hawl_started_on && anniversary_for(current_hawl_started_on)
  end

  def anniversary_for(start_date)
    calendar.year_after(start_date)
  end

  def items_on(date)
    rules.items_on(date)
  end

  # Totals for one day from a set of rule items. The daily history and the
  # what-if scenarios both go through here, so they cannot disagree.
  def summarize(date, items)
    missing_categories = items.select(&:missing_data?).map(&:category).uniq
    review = items.any? { |item| item.needs_review? && item.original_amount.to_d.nonzero? }

    by_category = Hash.new { |hash, key| hash[key] = BigDecimal("0") }
    items.each do |item|
      next if item.converted_amount.nil?

      by_category[item.category] += item.deducted? || item.included? ? item.counted_amount : item.converted_amount
    end

    gross = items.select(&:included?).sum(BigDecimal("0")) { |item| item.counted_amount.to_d }
    gross += in_transit_on(date, items)
    deductions = items.select(&:deducted?).sum(BigDecimal("0")) { |item| item.counted_amount.to_d }
    nisab = ledger.nisab_on(date)&.dig(:amount)

    Day.new(
      date: date, gross_assets: gross, deductions: deductions, net: gross - deductions,
      nisab: nisab, by_category: {}.merge(by_category).freeze, missing_categories: missing_categories.freeze, review: review
    )
  end

  private
    def days_by_date
      @days_by_date ||= days.index_by(&:date)
    end

    def build_days
      first = ledger.first_date
      return [] if first.nil?

      (first..ledger.as_of).map { |date| evaluate(date) }
    end

    def evaluate(date)
      summarize(date, rules.items_on(date))
    end

    # Money that has left one counted account and not yet reached another, so
    # the two legs of an internal transfer recorded on different days do not
    # look like a drop (or a jump) in wealth.
    def in_transit_on(date, items)
      spanning = transfers_across_days.select { |transfer| date >= transfer[:early] && date < transfer[:late] }
      return BigDecimal("0") if spanning.empty?

      included_ids = items.select(&:included?).map { |item| item.account.id }.to_set
      spanning.sum(BigDecimal("0")) do |transfer|
        next 0 unless included_ids.include?(transfer[:out_account_id]) && included_ids.include?(transfer[:in_account_id])

        transfer[:amount]
      end
    end

    # Transfers whose legs land on different days, with the dates they span
    # and the signed amount in transit, worked out once for the whole history.
    def transfers_across_days
      @transfers_across_days ||= ledger.transfers.filter_map do |transfer|
        out, inflow = transfer[:outflow], transfer[:inflow]
        next if out[:date] == inflow[:date]

        early, late = [ out[:date], inflow[:date] ].minmax
        amount = ledger.convert(out[:amount], out[:currency], out[:date]) || 0
        {
          early: early, late: late, out_account_id: out[:account_id], in_account_id: inflow[:account_id],
          amount: out[:date] < inflow[:date] ? amount : -amount
        }
      end
    end

    def run_hawl
      @events = []
      @anniversaries = []
      @current_hawl_started_on = nil

      hawl_start = nil
      anniversary = nil
      below_nisab = false

      days.each_with_index do |day, index|
        if hawl_start.nil?
          next unless day.at_or_above_nisab?

          hawl_start = starting_date(day, index)
          anniversary = anniversary_for(hawl_start)
          type = index.zero? ? :first_observed_above : :nisab_reached
          @events << Event.new(type: type, date: day.date, details: { hawl_started_on: hawl_start })
          below_nisab = false

          # A known start before the records can have anniversaries Sure holds
          # no data for; each is reported as insufficient data.
          while anniversary < day.date
            @anniversaries << Anniversary.new(hawl_started_on: hawl_start, anniversary_on: anniversary,
                                              status: "insufficient_data", net: nil, nisab: nil, zakat_due: nil)
            hawl_start = anniversary
            anniversary = anniversary_for(hawl_start)
          end
        end

        if day.date == anniversary
          result = close_hawl(hawl_start, day)
          @anniversaries << result
          @events << Event.new(type: :anniversary, date: day.date, details: { status: result.status, zakat_due: result.zakat_due })

          if result.status == "due"
            hawl_start = day.date
            anniversary = anniversary_for(hawl_start)
          else
            hawl_start = nil
            anniversary = nil
          end
          below_nisab = false
          next
        end

        next unless day.known?

        if day.gross_assets <= 0
          @events << Event.new(type: :depleted, date: day.date, details: { hawl_started_on: hawl_start })
          hawl_start = nil
          anniversary = nil
          below_nisab = false
        elsif day.net < day.nisab && !below_nisab
          @events << Event.new(type: :below_nisab, date: day.date, details: { hawl_started_on: hawl_start })
          below_nisab = true
        elsif day.net >= day.nisab && below_nisab
          @events << Event.new(type: :back_above_nisab, date: day.date, details: { hawl_started_on: hawl_start })
          below_nisab = false
        end
      end

      @current_hawl_started_on = hawl_start
    end

    # The first recorded day already above nisab cannot show when the hawl
    # really began; a start date the user knows takes its place.
    def starting_date(day, index)
      return day.date unless index.zero? && known_hawl_started_on.present?

      [ known_hawl_started_on, day.date ].min
    end

    def close_hawl(hawl_start, day)
      status, due = if !day.known?
        [ "insufficient_data", nil ]
      elsif day.net >= day.nisab
        [ "due", (day.net * rate).round(2) ]
      else
        [ "below_nisab", BigDecimal("0") ]
      end

      Anniversary.new(
        hawl_started_on: hawl_start, anniversary_on: day.date, status: status,
        net: day.known? ? day.net : nil, nisab: day.nisab, zakat_due: due
      )
    end
end
