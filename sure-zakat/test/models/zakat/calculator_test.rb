require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

class Zakat::CalculatorTest < ActiveSupport::TestCase
  include ZakatTestHelper

  START = Date.new(2024, 1, 1)

  setup do
    zakat_setup(start_on: START)
    @cash = zakat_account(Depository, name: "Cash")
  end

  test "wealth exactly at the nisab starts the hawl and is due at the anniversary" do
    balances!(@cash, START => ZakatTestHelper::NISAB_AT_100)

    calculator = zakat_report.calculator
    anniversary = calculator.anniversaries.first

    assert_equal :first_observed_above, calculator.events.first.type
    assert_equal lunar_anniversary(START), anniversary.anniversary_on
    assert_equal "due", anniversary.status
    assert_equal BigDecimal("212.50"), anniversary.zakat_due
  end

  test "wealth one cent below the nisab never starts a hawl" do
    balances!(@cash, START => ZakatTestHelper::NISAB_AT_100 - BigDecimal("0.01"))

    report = zakat_report

    assert_nil report.hawl_started_on
    assert_empty report.calculator.anniversaries
    assert_equal Zakat::Report::STATUS_BELOW_NISAB, report.status
  end

  test "zakat is 2.5 percent of all net wealth, not only the part above the nisab" do
    balances!(@cash, START => 20_000)

    assert_equal BigDecimal("500.00"), zakat_report.calculator.anniversaries.first.zakat_due
  end

  test "a temporary drop below the nisab does not reset the hawl" do
    balances!(@cash, START => 10_000, Date.new(2024, 5, 1) => 5_000, Date.new(2024, 8, 1) => 10_000)

    calculator = zakat_report.calculator
    first = calculator.anniversaries.first

    assert_equal START, first.hawl_started_on
    assert_equal "due", first.status
    assert_equal %i[first_observed_above below_nisab back_above_nisab anniversary], calculator.events.first(4).map(&:type)
  end

  test "losing all wealth ends the hawl and a new one starts when the nisab is reached again" do
    restart = Date.new(2024, 6, 1)
    balances!(@cash, START => 10_000, Date.new(2024, 5, 1) => 0, restart => 10_000)

    calculator = zakat_report.calculator

    assert_includes calculator.events.map(&:type), :depleted
    assert_equal restart, calculator.anniversaries.first.hawl_started_on
    assert_equal lunar_anniversary(restart), calculator.anniversaries.first.anniversary_on
  end

  test "below the nisab on the anniversary means nothing is due and the hawl ends" do
    anniversary = lunar_anniversary(START)
    balances!(@cash, START => 10_000, anniversary - 30.days => 5_000, anniversary + 30.days => 10_000)

    calculator = zakat_report.calculator
    first = calculator.anniversaries.first

    assert_equal "below_nisab", first.status
    assert_equal 0, first.zakat_due
    assert_equal anniversary + 30.days, calculator.anniversaries.second.hawl_started_on
  end

  test "a falling gold price alone can bring wealth up to the nisab" do
    crossing = Date.new(2024, 3, 1)
    gold_prices!(from: START - 7.days, to: crossing - 1.day, price: 110)
    balances!(@cash, START => 9_000)

    calculator = zakat_report.calculator
    reached = calculator.events.find { |event| event.type == :nisab_reached }

    assert_equal crossing, reached.date
    assert_equal crossing, calculator.anniversaries.first.hawl_started_on
  end

  test "the last gold quote is used for up to four days, then the nisab is unknown" do
    GoldPrice.where(quoted_on: Date.current - 7.days..).delete_all
    balances!(@cash, START => 10_000)

    report = zakat_report

    assert_not_nil report.nisab_details_on(Date.current - 4.days)
    assert_nil report.nisab_details_on(Date.current)
    assert_not report.today.known?
  end

  test "a manual quote replaces the provider quote for that day only in its family" do
    GoldPrice.create!(family: @family, quoted_on: Date.current, price_per_gram: 120, currency: "USD",
                      source: "manual", source_reference: "Local gold market", retrieved_at: Time.current)
    balances!(@cash, START => 10_000)

    report = zakat_report

    assert_equal BigDecimal("10200"), report.nisab_details_on(Date.current)[:amount]
    assert_equal ZakatTestHelper::NISAB_AT_100, report.nisab_details_on(Date.current - 1.day)[:amount]
    other_family_quote = GoldPrice.visible_to(families(:dylan_family)).where(quoted_on: Date.current).pluck(:source)
    assert_equal [ "frankfurter" ], other_family_quote
  end

  test "a transfer between counted accounts is one event even when its legs land on different days" do
    savings = zakat_account(Depository, name: "Savings")
    balances!(@cash, START => 10_000, Date.new(2024, 3, 1) => 0)
    balances!(savings, START => 0, Date.new(2024, 3, 3) => 10_000)
    transfer = Transfer::Creator.new(family: @family, source_account_id: @cash.id, destination_account_id: savings.id,
                                     date: Date.new(2024, 3, 1), amount: 10_000).create
    transfer.inflow_transaction.entry.update!(date: Date.new(2024, 3, 3))

    calculator = zakat_report.calculator

    assert_equal BigDecimal("10000"), calculator.day_on(Date.new(2024, 3, 2)).net
    assert_not_includes calculator.events.map(&:type), :depleted
    assert_equal START, calculator.anniversaries.first.hawl_started_on
  end

  test "a known hawl start before the records is used, with earlier anniversaries reported as missing data" do
    @user.create_zakat_profile!(known_hawl_started_on: Date.new(2022, 6, 1))
    balances!(@cash, START => 10_000)

    report = zakat_report
    statuses = report.calculator.anniversaries.map(&:status)

    assert_equal Date.new(2022, 6, 1), report.calculator.anniversaries.first.hawl_started_on
    assert_equal "insufficient_data", statuses.first
    assert_includes statuses, "due"
  end

  test "a missing installment leaves the day unknown instead of guessing" do
    debt = zakat_account(OtherLiability, name: "Debt")
    balances!(@cash, START => 10_000)
    balances!(debt, START => 1_000)

    report = zakat_report

    assert_not report.today.known?
    assert_equal Zakat::Report::STATUS_INSUFFICIENT, report.status
  end

  test "past anniversary results are kept, and a changed result supersedes the old one" do
    balances!(@cash, START => 10_000)
    zakat_report.record_anniversaries!
    first = @user.zakat_anniversaries.current.order(:anniversary_on).first

    assert_equal BigDecimal("250"), first.zakat_due
    assert_equal "cash", first.breakdown.first["category"]

    @cash.balances.where(date: START).update_all(start_cash_balance: 20_000)
    zakat_report.record_anniversaries!

    assert_not_nil first.reload.superseded_at
    assert_equal BigDecimal("500"), @user.zakat_anniversaries.current.find_by(anniversary_on: first.anniversary_on).zakat_due
  end
end
