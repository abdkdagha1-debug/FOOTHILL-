# The year the hawl is counted in. The Hijri year is the default. A user may
# count it in Gregorian years instead, at 2.577%: 2.5% scaled by the extra
# days of the solar year (2.5 × 365 ÷ 354), as AAOIFI Shari'ah Standard 35 and
# Egypt's Dar al-Ifta set out. The calendar also sets how far ahead "the coming
# year" reaches when debts due within it are deducted.
class Zakat::HawlCalendar
  RATES = { "hijri" => BigDecimal("0.025"), "gregorian" => BigDecimal("0.02577") }.freeze
  NAMES = RATES.keys.freeze
  DEFAULT = "hijri"

  attr_reader :name

  def self.for(name)
    new(NAMES.include?(name.to_s) ? name.to_s : DEFAULT)
  end

  def initialize(name)
    @name = name
  end

  def rate = RATES.fetch(name)
  def gregorian? = name == "gregorian"

  # "2.5%" or "2.577%".
  def percent
    "#{(rate * 100).to_s('F').sub(/\.0\z/, '')}%"
  end

  # The anniversary of `date` one year on in this calendar.
  def year_after(date)
    gregorian? ? date.next_year : Zakat::HijriDate.from_date(date).next_year.to_date
  end
end
