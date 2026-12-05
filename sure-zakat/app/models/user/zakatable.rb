# Zakat is assessed per person over the accounts they count in their own
# finances (owned, or shared with "include in finances"), the same set their
# dashboard totals use.
module User::Zakatable
  extend ActiveSupport::Concern

  included do
    has_one :zakat_profile, class_name: "Zakat::Profile", dependent: :destroy
    has_many :zakat_anniversaries, class_name: "Zakat::Anniversary", dependent: :destroy
  end

  def zakat_accounts
    family.accounts
      .included_in_finances_for(self)
      .where(status: Account::HISTORICAL_STATUSES)
      .includes(:accountable)
  end

  def zakat_report(as_of: Date.current)
    Zakat::Report.new(user: self, as_of: as_of)
  end

  def zakat_profile_or_default
    zakat_profile || build_zakat_profile
  end

  def zakat_hawl_calendar
    Zakat::HawlCalendar.for(preferences&.dig("zakat_hawl_calendar"))
  end

  def update_zakat_hawl_calendar(name)
    return false unless Zakat::HawlCalendar::NAMES.include?(name.to_s)

    with_locked_preferences { |prefs| prefs["zakat_hawl_calendar"] = name.to_s }
    true
  end

  # The expense that paid the Zakat of the hawl that started on `started_on`,
  # if it still exists.
  def zakat_payment_for(started_on)
    entry_id = preferences&.dig("zakat_payments", started_on.iso8601)
    entry_id && family.entries.find_by(id: entry_id)
  end

  def record_zakat_payment(started_on, entry)
    with_locked_preferences { |prefs| (prefs["zakat_payments"] ||= {})[started_on.iso8601] = entry.id }
  end
end
