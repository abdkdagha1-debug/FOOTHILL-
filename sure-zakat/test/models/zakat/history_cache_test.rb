require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

class Zakat::HistoryCacheTest < ActiveSupport::TestCase
  include ZakatTestHelper

  START = Date.new(2024, 1, 1)

  setup do
    zakat_setup(start_on: START)
    @cash = zakat_account(Depository, name: "Cash")
    balances!(@cash, START => 10_000)
  end

  test "the daily history is reused until a record behind it changes" do
    first = zakat_report.calculator.days
    assert first.equal?(zakat_report.calculator.days), "unchanged data reuses the history"

    balances!(@cash, Date.current => 20_000)
    after_balance = zakat_report.calculator.days
    assert_not first.equal?(after_balance), "a new balance must not reuse the history"
    assert_equal BigDecimal("20000"), after_balance.last.net

    investment = zakat_account(Investment, name: "Shares")
    balances!(investment, START => 4_000)
    before_intent = zakat_report.calculator.days
    Zakat::HoldingIntent.create!(account: investment, intent: "trade", effective_on: START)
    assert_equal BigDecimal("24000"), zakat_report.calculator.days.last.net
    assert_equal BigDecimal("20000"), before_intent.last.net
  end

  test "moving value between accounts with bulk updates that skip timestamps refreshes the history" do
    shares = zakat_account(Investment, name: "Trading")
    balances!(shares, START => 5_000)
    Zakat::HoldingIntent.create!(account: shares, intent: "trade", effective_on: START)
    before = zakat_report.calculator.days.last
    assert_equal BigDecimal("10000"), before.by_category["cash"]

    @cash.balances.where(date: START).update_all("start_cash_balance = start_cash_balance - 1000")
    shares.balances.where(date: START).update_all("start_cash_balance = start_cash_balance + 1000")

    after = zakat_report.calculator.days.last
    assert_equal before.net, after.net
    assert_equal BigDecimal("9000"), after.by_category["cash"]
    assert_equal BigDecimal("6000"), after.by_category["trade_investments"]
  end

  test "a changed gold price or exchange rate refreshes the history" do
    first = zakat_report.calculator.days
    GoldPrice.where(family_id: [ nil, @family.id ]).update_all("price_per_gram = price_per_gram + 1")
    second = zakat_report.calculator.days
    assert_not first.equal?(second), "a changed gold price must not reuse the history"

    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: START, rate: 1.1)
    assert_not second.equal?(zakat_report.calculator.days), "a new exchange rate must not reuse the history"
  end

  test "a cached day cannot be changed by whoever reads it" do
    day = zakat_report.calculator.days.last

    assert day.by_category.frozen?
    assert_equal 0, day.by_category["crypto"].to_d
    assert_raises(FrozenError) { day.by_category["cash"] = 0 }
  end
end
