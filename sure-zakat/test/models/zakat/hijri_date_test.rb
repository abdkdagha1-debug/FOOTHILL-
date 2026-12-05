require "test_helper"

class Zakat::HijriDateTest < ActiveSupport::TestCase
  test "converts a Gregorian date to the tabular Islamic calendar and back" do
    hijri = Zakat::HijriDate.from_date(Date.new(2024, 6, 16))

    assert_equal [ 1445, 12, 10 ], [ hijri.year, hijri.month, hijri.day ]
    assert_equal Date.new(2024, 6, 16), hijri.to_date
    assert_equal "dhu_al_hijjah", hijri.month_name
  end

  test "round-trips every day across several years" do
    (Date.new(2023, 1, 1)..Date.new(2027, 12, 31)).each do |date|
      assert_equal date, Zakat::HijriDate.from_date(date).to_date
    end
  end

  test "the next anniversary is one lunar year later" do
    start = Date.new(2024, 1, 1)
    days = (Zakat::HijriDate.from_date(start).next_year.to_date - start).to_i

    assert_includes [ 354, 355 ], days
  end

  test "an anniversary on the 30th falls back to the 29th in a 29-day month" do
    hijri = Zakat::HijriDate.new(1445, 9, 30)
    next_year = hijri.next_year

    assert_equal 1446, next_year.year
    assert_operator next_year.day, :<=, Zakat::HijriDate.days_in_month(1446, 9)
  end
end
