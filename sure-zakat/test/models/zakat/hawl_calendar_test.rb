require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

class Zakat::HawlCalendarTest < ActiveSupport::TestCase
  include ZakatTestHelper

  START = Date.new(2024, 1, 1)

  setup do
    zakat_setup(start_on: START)
    @cash = zakat_account(Depository, name: "Cash")
    balances!(@cash, START => 10_000)
  end

  test "the Hijri year at 2.5% is the default, and anything else falls back to it" do
    assert_equal "hijri", @user.zakat_hawl_calendar.name
    assert_equal "hijri", Zakat::HawlCalendar.for("julian").name
    assert_equal "2.5%", Zakat::HawlCalendar.for("hijri").percent
    assert_equal "2.577%", Zakat::HawlCalendar.for("gregorian").percent
  end

  test "a Gregorian hawl falls on the same calendar date a year on and is due at 2.577%" do
    assert @user.update_zakat_hawl_calendar("gregorian")
    report = zakat_report
    first = report.calculator.anniversaries.first

    assert_equal START.next_year, first.anniversary_on
    assert_equal "due", first.status
    assert_equal (first.net * BigDecimal("0.02577")).round(2), first.zakat_due
    assert_equal BigDecimal("257.70"), first.zakat_due
  end

  test "a Hijri hawl ends about eleven days earlier, at 2.5%" do
    first = zakat_report.calculator.anniversaries.first

    assert_equal lunar_anniversary(START), first.anniversary_on
    assert first.anniversary_on < START.next_year
    assert_equal BigDecimal("250"), first.zakat_due
  end

  test "switching the hawl calendar supersedes the other calendar's anniversaries and keeps them for audit" do
    zakat_report.record_anniversaries!
    hijri = assert_current_anniversaries_match_calculation

    assert @user.update_zakat_hawl_calendar("gregorian")
    zakat_report.record_anniversaries!
    gregorian = assert_current_anniversaries_match_calculation
    assert_equal [ START.next_year, START.next_year(2) ], gregorian.map(&:anniversary_on)
    assert hijri.all? { |row| row.reload.superseded_at }, "Hijri rows are kept as superseded records"

    assert_no_difference "Zakat::Anniversary.count" do
      zakat_report.record_anniversaries!
    end

    assert @user.update_zakat_hawl_calendar("hijri")
    zakat_report.record_anniversaries!
    assert_equal hijri.map(&:anniversary_on), assert_current_anniversaries_match_calculation.map(&:anniversary_on)
    assert gregorian.all? { |row| row.reload.superseded_at }, "Gregorian rows are kept as superseded records"
    assert_equal hijri.size + gregorian.size, @user.zakat_anniversaries.superseded.count
  end

  test "an anniversary the records no longer reach is superseded" do
    zakat_report.record_anniversaries!
    recorded = assert_current_anniversaries_match_calculation
    assert recorded.any?

    @cash.balances.update_all(start_cash_balance: 0)
    zakat_report.record_anniversaries!

    assert_empty assert_current_anniversaries_match_calculation
    assert recorded.all? { |row| row.reload.superseded_at }
  end

  test "an unknown calendar is not saved" do
    assert_not @user.update_zakat_hawl_calendar("julian")
    assert_nil @user.reload.preferences&.dig("zakat_hawl_calendar")
  end

  private
    def assert_current_anniversaries_match_calculation
      expected = zakat_report.calculator.anniversaries.map { |result| [ result.anniversary_on, result.zakat_due&.to_d ] }
      current = @user.zakat_anniversaries.current.chronological.to_a
      assert_equal expected, current.map { |row| [ row.anniversary_on, row.zakat_due&.to_d ] }
      current
    end
end
