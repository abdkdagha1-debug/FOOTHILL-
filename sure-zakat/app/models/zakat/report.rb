# Everything the Zakat page shows for one user on one date, built from a
# single calculator run over the user's complete history. Display filters
# select from these results; they never change what is calculated.
class Zakat::Report
  STATUS_DUE = :due
  STATUS_ESTIMATE = :estimate
  STATUS_BELOW_NISAB = :below_nisab
  STATUS_INSUFFICIENT = :insufficient_data

  attr_reader :user, :as_of

  delegate :family, to: :user
  delegate :currency, to: :ledger

  def initialize(user:, as_of: Date.current)
    @user = user
    @as_of = as_of
  end

  def ledger
    @ledger ||= Zakat::Ledger.new(family: family, accounts: user.zakat_accounts, as_of: as_of)
  end

  def calculator
    @calculator ||= Zakat::Calculator.new(
      ledger: ledger,
      known_hawl_started_on: user.zakat_profile&.known_hawl_started_on,
      cache_key: history_fingerprint,
      calendar: calendar
    )
  end

  def calendar
    @calendar ||= user.zakat_hawl_calendar
  end

  delegate :rate, to: :calendar, prefix: :zakat

  # Changes whenever any record the daily history reads is added, changed or
  # removed: the accounts and their details, balances, entries and transfers,
  # holdings and their securities, intents, exchange rates and gold prices, or
  # the policy and date. Each table contributes a digest of the full content of
  # its rows, so an update that skips updated_at, or two that offset each
  # other, still changes it.
  def history_fingerprint
    ids = ledger.account_ids.sort
    currencies = (ledger.accounts.map(&:currency) + [ family.currency, Zakat::Ledger::NISAB_REFERENCE_CURRENCY ]).uniq
    holdings = Holding.where(account_id: ids)
    accountables = ledger.accounts.group_by(&:accountable_type).sort_by(&:first).map do |type, accounts|
      [ type, row_digest(type.constantize.where(id: accounts.map(&:accountable_id))) ]
    end

    parts = [
      Zakat::Knowledge.policy_version, calendar.name, as_of, family.id, family.currency, ids, accountables,
      row_digest(Account.where(id: ids)),
      row_digest(Balance.where(account_id: ids)),
      row_digest(Entry.where(account_id: ids)),
      row_digest(Transfer.all),
      row_digest(holdings),
      row_digest(Security.where(id: holdings.select(:security_id))),
      row_digest(Zakat::HoldingIntent.where(account_id: ids)),
      row_digest(ExchangeRate.where(from_currency: currencies).or(ExchangeRate.where(to_currency: currencies))),
      row_digest(GoldPrice.visible_to(family))
    ]
    Digest::SHA256.hexdigest(parts.to_json)
  end

  def accounts?
    ledger.accounts.any?
  end

  def today
    calculator.day_on(as_of)
  end

  def nisab
    today&.nisab
  end

  def net_wealth
    today&.net
  end

  def hawl_started_on
    calculator.current_hawl_started_on
  end

  def next_anniversary_on
    calculator.next_anniversary_on
  end

  def first_observed_above_nisab?
    calculator.events.any? { |event| event.type == :first_observed_above && event.date == calculator.current_hawl_started_on } &&
      user.zakat_profile&.known_hawl_started_on.blank?
  end

  # Result of the most recent anniversary that fell within the last hawl year:
  # the Zakat currently owed for a completed hawl.
  def latest_anniversary
    calculator.anniversaries.last
  end

  def due_anniversary
    anniversary = latest_anniversary
    return nil unless anniversary&.status == "due"
    return nil if calculator.anniversary_for(anniversary.anniversary_on) <= as_of

    anniversary
  end

  # A due anniversary was assessed on a complete day, so it stands even when
  # something is missing today.
  def status
    return STATUS_DUE if due_anniversary
    return STATUS_INSUFFICIENT if today.nil? || !today.known?
    return STATUS_ESTIMATE if hawl_started_on && today.at_or_above_nisab?

    STATUS_BELOW_NISAB
  end

  def estimated_zakat
    return nil unless today&.known? && hawl_started_on && today.at_or_above_nisab?

    (today.net * zakat_rate).round(2)
  end

  def policy_version
    Zakat::Knowledge.policy_version
  end

  # The date the page's headline amount is about: a completed hawl's
  # anniversary when Zakat is owed for it, otherwise today.
  def assessment_date
    due_anniversary&.anniversary_on || as_of
  end

  # Zakat for the assessment date: owed for a completed hawl, or an estimate.
  def headline_zakat
    due_anniversary&.zakat_due || estimated_zakat
  end

  # The receivable part of an amount can be paid now or deferred until the
  # money is collected. Without a recorded choice both options are shown.
  PaymentSplit = Data.define(:total, :deferred, :payable_now, :undecided)

  def payment_split(date = assessment_date, total = headline_zakat, items: items_on(date))
    return nil if total.nil?

    receivables = items.select { |item| item.category == "receivables" && item.included? }
    share = ->(items) { (items.sum(BigDecimal("0")) { |item| item.counted_amount.to_d } * zakat_rate).round(2) }
    deferred = [ share.call(receivables.select { |item| item.account.accountable.zakat_deferred? }), total ].min
    undecided = share.call(receivables.select { |item| item.account.accountable.zakat_payment_choice.blank? })

    PaymentSplit.new(total: total, deferred: deferred, payable_now: total - deferred, undecided: undecided)
  end

  def needs_review?
    today&.review || items_on(as_of).any?(&:problem?)
  end

  # One hawl from its start to its anniversary. A completed hawl carries the
  # anniversary's result; the hawl running today carries today's estimate.
  Hawl = Data.define(:started_on, :ends_on, :completed, :status, :net, :nisab, :zakat_due) do
    def key = started_on.iso8601
  end

  # Every hawl in the records, oldest first, ending with the one running today.
  def hawls
    @hawls ||= begin
      list = calculator.anniversaries.map do |result|
        Hawl.new(started_on: result.hawl_started_on, ends_on: result.anniversary_on, completed: true,
                 status: result.status.to_sym, net: result.net, nisab: result.nisab, zakat_due: result.zakat_due)
      end
      if hawl_started_on && next_anniversary_on && list.none? { |hawl| hawl.started_on == hawl_started_on }
        list << Hawl.new(started_on: hawl_started_on, ends_on: next_anniversary_on, completed: false,
                         status: current_hawl_status, net: net_wealth, nisab: nisab, zakat_due: estimated_zakat)
      end
      list.freeze
    end
  end

  def hawl_starting(date)
    date && hawls.find { |hawl| hawl.started_on == date }
  end

  # The hawl the headline is about: the one whose Zakat is due, otherwise the
  # one running today.
  def headline_hawl
    hawl_starting(due_anniversary&.hawl_started_on || hawl_started_on)
  end

  def items_on(date)
    @items_by_date ||= {}
    @items_by_date[date] ||= calculator.items_on(date)
  end

  def problem_items
    items_on(as_of).select(&:problem?)
  end

  def nisab_details_on(date)
    ledger.nisab_on(date)
  end

  def latest_gold_quote
    ledger.latest_gold_quote
  end

  def money(amount)
    amount && Money.new(amount, currency)
  end

  def timeline(filter)
    Zakat::Timeline.new(report: self, filter: filter)
  end

  # Stores each anniversary result. One that differs from what was stored
  # before supersedes the old row, so earlier results stay visible.
  def record_anniversaries!
    computed_at = Time.current
    Zakat::Anniversary.transaction do
      # Locking the user serialises recordings even when there is no current
      # row to lock yet.
      User.where(id: user.id).lock.pick(:id)
      current = user.zakat_anniversaries.current.lock.index_by(&:anniversary_on)
      results = calculator.anniversaries

      # A date the calculation no longer reaches (another hawl calendar, or
      # records that moved the hawl) stays only as a superseded record.
      current.except(*results.map(&:anniversary_on)).each_value { |row| row.update!(superseded_at: computed_at) }

      results.each do |result|
        attributes = {
          hawl_started_on: result.hawl_started_on, status: result.status,
          net_wealth: result.net, nisab: result.nisab, zakat_due: result.zakat_due,
          policy_version: policy_version
        }
        existing = current[result.anniversary_on]
        next if existing&.same_result?(attributes)

        existing&.update!(superseded_at: computed_at)
        user.zakat_anniversaries.create!(
          attributes.merge(anniversary_on: result.anniversary_on, currency: currency,
                           computed_at: computed_at, breakdown: breakdown_snapshot(result.anniversary_on))
        )
      end
    end
  end

  private
    def current_hawl_status
      return STATUS_INSUFFICIENT if today.nil? || !today.known?

      today.at_or_above_nisab? ? STATUS_ESTIMATE : STATUS_BELOW_NISAB
    end

    # Row count and the sum of a 64-bit hash of each whole row as text.
    def row_digest(relation)
      table = relation.klass.quoted_table_name
      relation.pick(Arel.sql("COUNT(*), SUM(hashtextextended(#{table}::text, 0)::numeric)"))
    end

    def breakdown_snapshot(date)
      items_on(date).map do |item|
        {
          account_id: item.account.id, account_name: item.account.name, category: item.category,
          treatment: item.treatment, original_amount: item.original_amount.to_s,
          original_currency: item.original_currency, rate: item.rate&.to_s,
          counted_amount: item.counted_amount.to_s, reason: item.reason
        }
      end
    end
end
