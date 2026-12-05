# Loads every record the Zakat rules read, in a handful of batched queries, and
# answers dated lookups from memory: an account's balance, an exchange rate and
# the nisab price on any day. Filters on the Zakat page never reach this class;
# it always holds the complete history of the accounts it was given.
class Zakat::Ledger
  NISAB_GRAMS = 85
  # Exchange rates are carried forward over weekends and holidays, like the
  # balance sheet does, but not across long provider gaps.
  MAX_RATE_AGE_DAYS = 7
  NISAB_REFERENCE_CURRENCY = "ILS".freeze

  attr_reader :family, :accounts, :currency, :as_of

  def initialize(family:, accounts:, as_of: Date.current)
    @family = family
    @accounts = accounts.to_a
    @currency = family.currency
    @as_of = as_of
  end

  def account_ids
    @account_ids ||= accounts.map(&:id)
  end

  def first_date
    @first_date ||= balances_by_account.values.filter_map { |rows| rows.first&.first }.min
  end

  # End-of-day balance in the account's own currency, or nil before the first
  # recorded balance. A liability's balance is the positive amount owed.
  def balance_on(account, date)
    rows = balances_by_account[account.id]
    return nil if rows.blank?

    index = rows.bsearch_index { |(row_date, _)| row_date > date }
    position = index.nil? ? rows.size - 1 : index - 1
    return nil if position.negative?

    rows[position].last
  end

  def first_balance_date(account)
    balances_by_account[account.id]&.first&.first
  end

  # Rate to convert one unit of `from` into the family currency on `date`.
  # Nil when no usable rate is close enough to the date.
  def rate_on(from, date, to: currency)
    return BigDecimal("1") if from == to

    rows = rates_by_pair[[ from, to ]]
    rate = latest_on(rows, date, MAX_RATE_AGE_DAYS)
    return rate if rate

    inverse = latest_on(rates_by_pair[[ to, from ]], date, MAX_RATE_AGE_DAYS)
    inverse && (BigDecimal("1") / inverse)
  end

  def convert(amount, from, date)
    return nil if amount.nil?
    return amount if from == currency

    rate = rate_on(from, date)
    rate && (amount * rate)
  end

  # Gold quote used for a date: a family's own dated observation wins over the
  # provider's for the same day; a quote counts only within GoldPrice::MAX_QUOTE_AGE_DAYS.
  def gold_quote_on(date, quote_currency: currency)
    rows = gold_by_currency[quote_currency]
    return nil if rows.blank?

    index = rows.bsearch_index { |quote| quote.quoted_on > date }
    position = index.nil? ? rows.size - 1 : index - 1
    return nil if position.negative?

    quote = rows[position]
    return nil if (date - quote.quoted_on).to_i > GoldPrice::MAX_QUOTE_AGE_DAYS

    quote
  end

  # Nisab in the family currency on a date: 85 grams of 24K gold. Uses a quote
  # in the family currency, or a shekel quote converted at that day's rate.
  def nisab_on(date)
    nisab_cache.fetch(date) do
      nisab_cache[date] = compute_nisab(date)
    end
  end

  def latest_gold_quote(quote_currency: NISAB_REFERENCE_CURRENCY)
    gold_by_currency[quote_currency]&.last
  end

  def transfers
    @transfers ||= load_transfers
  end

  private
    def nisab_cache
      @nisab_cache ||= {}
    end

    def compute_nisab(date)
      quote = gold_quote_on(date)
      if quote
        return { amount: quote.price_per_gram * NISAB_GRAMS, quote: quote, rate: nil }
      end

      ils_quote = gold_quote_on(date, quote_currency: NISAB_REFERENCE_CURRENCY)
      return nil if ils_quote.nil?

      rate = rate_on(NISAB_REFERENCE_CURRENCY, date)
      return nil if rate.nil?

      { amount: ils_quote.price_per_gram * NISAB_GRAMS * rate, quote: ils_quote, rate: rate }
    end

    def latest_on(rows, date, max_age_days)
      return nil if rows.blank?

      index = rows.bsearch_index { |(row_date, _)| row_date > date }
      position = index.nil? ? rows.size - 1 : index - 1
      return nil if position.negative?

      row_date, rate = rows[position]
      (date - row_date).to_i <= max_age_days ? rate : nil
    end

    def balances_by_account
      @balances_by_account ||= begin
        rows = Balance.joins(:account)
          .where(account_id: account_ids)
          .where("balances.currency = accounts.currency")
          .where(date: ..as_of)
          .order(:account_id, :date)
          .pluck(:account_id, :date, :end_balance)

        rows.group_by(&:first).transform_values { |account_rows| account_rows.map { |(_, date, balance)| [ date, balance ] } }
      end
    end

    def foreign_currencies
      (accounts.map(&:currency) + [ NISAB_REFERENCE_CURRENCY ]).uniq - [ currency ]
    end

    def rates_by_pair
      @rates_by_pair ||= begin
        rows = ExchangeRate
          .where(from_currency: foreign_currencies, to_currency: currency)
          .or(ExchangeRate.where(from_currency: currency, to_currency: foreign_currencies))
          .where(date: ..as_of)
          .where("rate > 0")
          .order(:date)
          .pluck(:from_currency, :to_currency, :date, :rate)

        rows.group_by { |(from, to, _, _)| [ from, to ] }
          .transform_values { |pair_rows| pair_rows.map { |(_, _, date, rate)| [ date, rate ] } }
      end
    end

    def gold_by_currency
      @gold_by_currency ||= begin
        quotes = GoldPrice.visible_to(family)
          .where(currency: [ currency, NISAB_REFERENCE_CURRENCY ].uniq, quoted_on: ..as_of)
          .order(:quoted_on)
          .to_a

        quotes.group_by(&:currency).transform_values do |currency_quotes|
          # One quote per day; the family's own observation wins over the provider's.
          currency_quotes.group_by(&:quoted_on).values.map { |same_day| same_day.find(&:manual?) || same_day.first }
        end
      end
    end

    # Transfers between two of the given accounts, with each leg's date, so an
    # internal move recorded on different days does not look like lost wealth.
    def load_transfers
      Transfer.joins(inflow_transaction: :entry)
        .joins("INNER JOIN transactions outflow_txn ON outflow_txn.id = transfers.outflow_transaction_id")
        .joins("INNER JOIN entries outflow_entries ON outflow_entries.entryable_id = outflow_txn.id AND outflow_entries.entryable_type = 'Transaction'")
        .where(entries: { account_id: account_ids })
        .where(outflow_entries: { account_id: account_ids })
        .pluck(
          "outflow_entries.account_id", "outflow_entries.date", "outflow_entries.amount", "outflow_entries.currency",
          "entries.account_id", "entries.date", "entries.amount", "entries.currency"
        )
        .map do |out_account, out_date, out_amount, out_currency, in_account, in_date, in_amount, in_currency|
          {
            outflow: { account_id: out_account, date: out_date, amount: out_amount.abs, currency: out_currency },
            inflow: { account_id: in_account, date: in_date, amount: in_amount.abs, currency: in_currency }
          }
        end
    end
end
