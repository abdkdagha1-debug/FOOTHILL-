require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

# The nisab is 85 g of 24K gold at the dated local price (Palestinian Dar
# al-Ifta), in shekels for a family that keeps its books in ILS.
class Zakat::PalestinianNisabTest < ActiveSupport::TestCase
  include ZakatTestHelper

  START = Date.new(2024, 1, 1)

  setup do
    zakat_setup(start_on: START)
    @family.update!(currency: "ILS")
    gold_prices!(from: START - 7.days, to: Date.current, price: 400, currency: "ILS")
    @cash = zakat_account(Depository, name: "Cash", currency: "ILS")
  end

  test "400 ILS per gram gives a 34,000 ILS nisab" do
    balances!(@cash, START => 1_000)

    assert_equal BigDecimal("34000"), zakat_report.nisab
  end

  test "exactly 34,000 at a completed hawl owes 850; the day before is only an estimate" do
    balances!(@cash, START => 34_000)
    anniversary_on = lunar_anniversary(START)

    result = zakat_report.calculator.anniversaries.first
    assert_equal anniversary_on, result.anniversary_on
    assert_equal "due", result.status
    assert_equal BigDecimal("850.00"), result.zakat_due

    day_before = zakat_report(as_of: anniversary_on - 1.day)
    assert_equal Zakat::Report::STATUS_ESTIMATE, day_before.status
    assert_equal BigDecimal("850.00"), day_before.estimated_zakat
  end

  test "a fall in the gold price alone can start the hawl" do
    crossing = Date.new(2025, 3, 1)
    balances!(@cash, START => 30_000)
    gold_prices!(from: crossing, to: Date.current, price: 350, currency: "ILS")

    report = zakat_report

    assert_equal :nisab_reached, report.calculator.events.first.type
    assert_equal crossing, report.calculator.events.first.date
  end

  test "a temporary dip below the nisab keeps the hawl; losing everything ends it" do
    balances!(@cash, START => 40_000, Date.new(2024, 5, 1) => 20_000, Date.new(2024, 6, 1) => 40_000)
    assert_equal "due", zakat_report.calculator.anniversaries.first.status

    @cash.balances.where(date: Date.new(2024, 5, 1)).update_all(balance: 0, start_cash_balance: 0)
    events = zakat_report.calculator.events.map(&:type)
    assert_includes events, :depleted
  end

  test "days without a dated gold price are unknown, and a present price does not prove a past crossing" do
    known_from = Date.new(2025, 6, 1)
    balances!(@cash, START => 50_000)
    GoldPrice.where(currency: %w[ILS USD], family_id: nil).where("quoted_on < ?", known_from).delete_all

    report = zakat_report

    assert_not report.calculator.day_on(START).known?
    assert_equal known_from, report.calculator.events.first.date
    assert report.calculator.anniversaries.none? { |result| result.anniversary_on < known_from }
  end

  test "a request for a silver nisab cannot change the threshold" do
    balances!(@cash, START => 1_000)

    assert_equal Zakat::Ledger::NISAB_GRAMS * 400, zakat_report.nisab
    assert_equal %w[nisab], Zakat::Knowledge.for_rule("nisab").select(&:ruling?).map(&:id)
  end
end
