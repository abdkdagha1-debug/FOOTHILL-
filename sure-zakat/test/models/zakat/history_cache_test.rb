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
    assert_same first, zakat_report.calculator.days

    balances!(@cash, Date.current => 20_000)
    after_balance = zakat_report.calculator.days
    assert_not_same first, after_balance
    assert_equal BigDecimal("20000"), after_balance.last.net

    investment = zakat_account(Investment, name: "Shares")
    balances!(investment, START => 4_000)
    before_intent = zakat_report.calculator.days
    Zakat::HoldingIntent.create!(account: investment, intent: "trade", effective_on: START)
    assert_equal BigDecimal("24000"), zakat_report.calculator.days.last.net
    assert_equal BigDecimal("20000"), before_intent.last.net
  end

  test "a cached day cannot be changed by whoever reads it" do
    day = zakat_report.calculator.days.last

    assert day.by_category.frozen?
    assert_equal 0, day.by_category["crypto"].to_d
    assert_raises(FrozenError) { day.by_category["cash"] = 0 }
  end
end
