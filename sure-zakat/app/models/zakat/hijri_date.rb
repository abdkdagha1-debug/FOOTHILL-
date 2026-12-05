# A date in the tabular (arithmetic) Islamic calendar: 30-year cycle, leap
# years 2, 5, 7, 10, 13, 16, 18, 21, 24, 26 and 29, civil epoch 16 July 622
# (Julian). It needs no lookup table and is deterministic, but it can differ
# by a day or two from calendars based on moon sighting or Umm al-Qura.
class Zakat::HijriDate
  include Comparable

  EPOCH_JD = 1_948_439.5
  MONTH_NAMES = %w[
    muharram safar rabi_al_awwal rabi_al_thani jumada_al_ula jumada_al_akhirah
    rajab shaban ramadan shawwal dhu_al_qadah dhu_al_hijjah
  ].freeze

  attr_reader :year, :month, :day

  class << self
    def from_date(date)
      jd = date.jd + 0.5
      year = ((30 * (jd - EPOCH_JD) + 10_646) / 10_631).floor
      month = [ 12, ((jd - (29 + to_jd(year, 1, 1))) / 29.5).ceil + 1 ].min
      day = (jd - to_jd(year, month, 1) + 1).to_i
      new(year, month, day)
    end

    def to_jd(year, month, day)
      day + (29.5 * (month - 1)).ceil + (year - 1) * 354 + ((3 + 11 * year) / 30).floor + EPOCH_JD - 1
    end

    def leap_year?(year)
      ((11 * year + 14) % 30) < 11
    end

    def days_in_month(year, month)
      month.odd? || (month == 12 && leap_year?(year)) ? 30 : 29
    end
  end

  def initialize(year, month, day)
    @year = year
    @month = month
    @day = day
  end

  def to_date
    Date.jd((self.class.to_jd(year, month, day) - 0.5).round)
  end

  # The same Hijri day one lunar year later. Day 30 falls back to 29 when the
  # target month is short.
  def next_year
    target_day = [ day, self.class.days_in_month(year + 1, month) ].min
    self.class.new(year + 1, month, target_day)
  end

  def month_name
    MONTH_NAMES[month - 1]
  end

  def <=>(other)
    [ year, month, day ] <=> [ other.year, other.month, other.day ]
  end

  def to_s
    format("%04d-%02d-%02d", year, month, day)
  end
end
