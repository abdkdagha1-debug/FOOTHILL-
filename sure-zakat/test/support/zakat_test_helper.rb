# Builds small, explicit histories for the Zakat engine: accounts with daily
# end balances set on the dates they change, and 24K gold quotes.
module ZakatTestHelper
  # 85 g × 100 per gram.
  NISAB_AT_100 = BigDecimal("8500")

  def zakat_setup(start_on: Date.new(2024, 1, 1), today: Date.new(2026, 12, 4))
    @family = families(:empty)
    @family.update!(currency: "USD")
    @user = users(:empty)
    travel_to today
    gold_prices!(from: start_on - 7.days, to: today, price: 100)
  end

  def zakat_account(type, name: type.name, currency: "USD", **accountable_attributes)
    @family.accounts.create!(
      name: name, owner: @user, currency: currency, balance: 0, status: "active",
      accountable: type.new(accountable_attributes)
    )
  end

  # Sets the account's end balance on each date given; it holds until the
  # next date, as stored daily balances do.
  def balances!(account, by_date)
    by_date.each do |date, amount|
      account.balances.create!(
        date: date, balance: amount, currency: account.currency,
        start_cash_balance: amount, start_non_cash_balance: 0, flows_factor: 1
      )
    end
  end

  def gold_prices!(from:, to:, price:, currency: "USD")
    rows = (from..to).map do |date|
      { family_id: nil, quoted_on: date, price_per_gram: price, currency: currency, karat: 24,
        source: "frankfurter", source_reference: GoldPrice::Provided::SOURCE_REFERENCE, retrieved_at: Time.current }
    end
    GoldPrice.upsert_all(rows, unique_by: :index_gold_prices_uniqueness, update_only: %i[price_per_gram])
  end

  def zakat_report(as_of: Date.current)
    Zakat::Report.new(user: @user.reload, as_of: as_of)
  end

  def lunar_anniversary(date)
    Zakat::HijriDate.from_date(date).next_year.to_date
  end
end
