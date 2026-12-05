# Decides, for one account on one date, whether its value counts toward Zakat,
# is deducted, or is left out, and why. Every amount the page shows comes from
# these items, so the summary, the chart and the breakdown always agree.
class Zakat::Rules
  Item = Data.define(
    :account, :category, :treatment, :original_amount, :original_currency,
    :rate, :converted_amount, :counted_amount, :reason, :rule
  ) do
    def included? = treatment == :included
    def deducted? = treatment == :deducted
    def excluded? = treatment == :excluded
    def needs_review? = treatment == :needs_review
    def missing_data? = treatment == :missing_data
    def problem? = needs_review? || missing_data?
  end

  ASSET_CATEGORIES = %w[cash trade_investments long_term_investments trade_property precious_metals receivables crypto].freeze
  DEDUCTION_CATEGORIES = %w[credit_cards loans other_liabilities].freeze
  CHART_CATEGORIES = (ASSET_CATEGORIES + DEDUCTION_CATEGORIES).freeze

  # The rate for a Hijri hawl; the user's calendar decides the rate applied.
  ZAKAT_RATE = Zakat::HawlCalendar::RATES.fetch("hijri")
  # Share of a long-term equity holding counted when the companies' zakatable
  # assets are unknown. An estimate, so the item says so.
  LONG_TERM_EQUITY_PROXY = BigDecimal("0.25")

  # Tickers the approved crypto source classifies by name. Anything else is
  # never guessed: it needs review until the user's intent settles it.
  CRYPTO_ALWAYS_COUNTED = %w[BTC USDT USDC PAXG].freeze
  CRYPTO_BY_INTENT = %w[ETH SOL].freeze

  attr_reader :ledger, :calendar

  def initialize(ledger, calendar: Zakat::HawlCalendar.for(nil))
    @ledger = ledger
    @calendar = calendar
    @intents = Zakat::HoldingIntent.where(account_id: ledger.account_ids).chronological.group_by(&:account_id)
  end

  # balance_overrides (account id => balance in the account's currency) lets a
  # what-if scenario run through exactly these rules without touching records.
  def items_on(date, balance_overrides: {})
    ledger.accounts.filter_map { |account| item_for(account, date, balance_overrides.fetch(account.id) { ledger.balance_on(account, date) }) }
  end

  def intent_on(account, date)
    Array(@intents[account.id]).reverse.find { |intent| intent.effective_on <= date }
  end

  def intent_history(account)
    Array(@intents[account.id])
  end

  # Last day of the hawl year (Hijri or Gregorian) that starts after `date`.
  def year_end(date)
    calendar.year_after(date)
  end

  private
    def item_for(account, date, balance)
      return nil if balance.nil?

      case account.accountable_type
      when "Depository" then asset_item(account, date, balance, "cash", :included, "cash", "cash")
      when "Investment" then investment_item(account, date, balance)
      when "Property" then property_item(account, date, balance)
      when "Crypto" then crypto_item(account, date, balance)
      when "Vehicle" then asset_item(account, date, balance, "personal_use", :excluded, "personal_use", "personal_use")
      when "OtherAsset" then other_asset_item(account, date, balance)
      when "CreditCard" then liability_item(account, date, balance, "credit_cards", balance, "credit_card_due", "installments")
      when "Loan" then loan_item(account, date, balance)
      when "OtherLiability" then other_liability_item(account, date, balance)
      end
    end

    def asset_item(account, date, balance, category, treatment, reason, rule, share: 1)
      converted = ledger.convert(balance, account.currency, date)
      return missing_rate_item(account, date, balance, category) if converted.nil?

      counted = treatment == :included ? (converted * share).round(4) : 0
      build(account, date, category, treatment, balance, converted, counted, reason, rule)
    end

    def review_item(account, date, balance, category, reason, rule)
      build(account, date, category, :needs_review, balance, ledger.convert(balance, account.currency, date), 0, reason, rule)
    end

    def investment_item(account, date, balance)
      intent = intent_on(account, date)
      if intent&.trade?
        asset_item(account, date, balance, "trade_investments", :included, "held_for_trade", "trade_investments")
      elsif intent&.long_term? || intent&.rental?
        asset_item(account, date, balance, "long_term_investments", :included, "long_term_proxy", "long_term_investments",
                   share: LONG_TERM_EQUITY_PROXY)
      else
        review_item(account, date, balance, "trade_investments", "investment_intent_unknown", "trade_investments")
      end
    end

    def property_item(account, date, balance)
      intent = intent_on(account, date)
      if intent&.trade?
        asset_item(account, date, balance, "trade_property", :included, "held_for_trade", "trade_property")
      elsif intent&.rental?
        asset_item(account, date, balance, "rental_property", :excluded, "held_for_rental", "rental")
      else
        review_item(account, date, balance, "trade_property", "property_intent_unknown", "trade_property")
      end
    end

    def crypto_item(account, date, balance)
      treatments = crypto_codes(account, date).map { |code| crypto_treatment(code, intent_on(account, date)) }
      treatments = [ crypto_treatment(nil, intent_on(account, date)) ] if treatments.empty?

      treatment, reason = treatments.uniq.one? ? treatments.first : [ :needs_review, "crypto_mixed" ]
      return review_item(account, date, balance, "crypto", reason, "crypto") if treatment == :needs_review

      asset_item(account, date, balance, "crypto", treatment, reason, "crypto")
    end

    def crypto_treatment(code, intent)
      return [ :included, "crypto_counted" ] if CRYPTO_ALWAYS_COUNTED.include?(code)
      return [ :included, "crypto_resale" ] if intent&.resale?
      return [ :excluded, "crypto_network_use" ] if intent&.network_use?

      [ :needs_review, CRYPTO_BY_INTENT.include?(code) ? "crypto_intent_unknown" : "crypto_unclassified" ]
    end

    # Tickers the account held on `date` ("CRYPTO:BTC" -> "BTC"): the positive
    # holdings of its latest snapshot on or before that date. Before the first
    # snapshot there are none, and the wallet's intent alone decides.
    def crypto_codes(account, date)
      snapshots = crypto_snapshots(account)
      index = snapshots.bsearch_index { |(snapshot_date, _)| snapshot_date > date }
      position = index.nil? ? snapshots.size - 1 : index - 1
      position.negative? ? [] : snapshots[position].last
    end

    # [[date, tickers held that day]], oldest first.
    def crypto_snapshots(account)
      @crypto_snapshots ||= {}
      @crypto_snapshots[account.id] ||= account.holdings.joins(:security).where("holdings.qty > 0")
        .order("holdings.date").pluck("holdings.date", "securities.ticker")
        .group_by(&:first)
        .map { |snapshot_date, rows| [ snapshot_date, rows.map { |(_, ticker)| ticker.to_s.split(":").last.to_s.upcase }.compact_blank.uniq ] }
    end

    def other_asset_item(account, date, balance)
      case account.accountable.subtype
      when "gold", "silver"
        asset_item(account, date, balance, "precious_metals", :included, "precious_metal", "precious_metals")
      when "receivable"
        receivable_item(account, date, balance)
      else
        asset_item(account, date, balance, "other_assets", :excluded, "other_asset", "other_assets")
      end
    end

    def receivable_item(account, date, balance)
      case account.accountable.zakat_debt_status
      when "unrecoverable"
        asset_item(account, date, balance, "receivables", :excluded, "receivable_unrecoverable", "receivables_doubtful")
      when "denied"
        asset_item(account, date, balance, "receivables", :excluded, "receivable_denied", "receivables_doubtful")
      else
        asset_item(account, date, balance, "receivables", :included, "receivable_outstanding", "receivables")
      end
    end

    def liability_item(account, date, balance, category, deductible, reason, rule)
      converted = ledger.convert(balance, account.currency, date)
      return missing_rate_item(account, date, balance, category) if converted.nil?

      deductible = deductible.clamp(0, balance)
      counted = ledger.convert(deductible, account.currency, date)
      build(account, date, category, :deducted, balance, converted, counted, reason, rule)
    end

    # Only what falls due within the coming hawl year is deducted: payments
    # already overdue plus the principal of scheduled instalments up to the
    # next anniversary of this date. The rest of the principal is not.
    def loan_item(account, date, balance)
      loan = account.accountable
      unless loan.amortizable? && loan.amortization_schedule.present?
        converted = ledger.convert(balance, account.currency, date)
        return build(account, date, "loans", :missing_data, balance, converted, 0, "loan_schedule_missing", "installments")
      end

      schedule = loan_schedule(account)
      window_end = year_end(date)
      paid_by_date = schedule.last_index_on(date)
      upcoming = schedule.principal_through(schedule.last_index_on(window_end)) - schedule.principal_through(paid_by_date)
      scheduled_balance = paid_by_date ? schedule.payments[paid_by_date].ending_balance.amount : loan.original_balance.amount
      overdue = [ balance - scheduled_balance, 0 ].max

      liability_item(account, date, balance, "loans", overdue + upcoming, "loan_installments", "installments")
    end

    # A loan's payments in date order with running principal totals, so each
    # day's window is two binary searches instead of a scan of the schedule.
    LoanSchedule = Data.define(:payments, :dates, :cumulative_principal) do
      def self.for(payments)
        payments = payments.sort_by(&:date)
        running = BigDecimal("0")
        new(payments: payments, dates: payments.map(&:date),
            cumulative_principal: payments.map { |payment| running += payment.principal.amount.to_d })
      end

      # Index of the last payment on or before `date`, or nil.
      def last_index_on(date)
        index = dates.bsearch_index { |payment_date| payment_date > date }
        position = index.nil? ? dates.size - 1 : index - 1
        position.negative? ? nil : position
      end

      def principal_through(index)
        index ? cumulative_principal[index] : BigDecimal("0")
      end
    end

    def loan_schedule(account)
      @loan_schedules ||= {}
      @loan_schedules[account.id] ||= LoanSchedule.for(account.accountable.amortization_schedule.payments)
    end

    def other_liability_item(account, date, balance)
      installment = account.accountable.monthly_installment
      if installment.blank?
        converted = ledger.convert(balance, account.currency, date)
        return build(account, date, "other_liabilities", :missing_data, balance, converted, 0, "installment_missing", "installments")
      end

      months = months_until(date, year_end(date))
      liability_item(account, date, balance, "other_liabilities", installment * months, "liability_installments", "installments")
    end

    # Whole monthly due dates in (date, window_end].
    def months_until(date, window_end)
      count = 0
      count += 1 while date >> (count + 1) <= window_end
      count
    end

    def missing_rate_item(account, date, balance, category)
      build(account, date, category, :missing_data, balance, nil, 0, "exchange_rate_missing", "currency")
    end

    def build(account, date, category, treatment, original, converted, counted, reason, rule)
      rate = account.currency == ledger.currency ? nil : ledger.rate_on(account.currency, date)
      Item.new(
        account: account, category: category, treatment: treatment,
        original_amount: original, original_currency: account.currency,
        rate: rate, converted_amount: converted, counted_amount: counted || 0,
        reason: reason, rule: rule
      )
    end
end
