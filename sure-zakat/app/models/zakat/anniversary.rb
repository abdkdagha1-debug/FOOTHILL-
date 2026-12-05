# The result recorded when a hawl reached its anniversary. If a later change to
# the records alters that result, the old row is superseded rather than
# rewritten, so the family can see what was shown before.
class Zakat::Anniversary < ApplicationRecord
  self.table_name = "zakat_anniversaries"

  STATUSES = %w[due below_nisab insufficient_data].freeze

  belongs_to :user

  validates :hawl_started_on, :anniversary_on, :currency, :computed_at, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :current, -> { where(superseded_at: nil) }
  scope :superseded, -> { where.not(superseded_at: nil) }
  scope :chronological, -> { order(:anniversary_on) }

  def zakat_due_money
    zakat_due && Money.new(zakat_due, currency)
  end

  def net_wealth_money
    net_wealth && Money.new(net_wealth, currency)
  end

  def nisab_money
    nisab && Money.new(nisab, currency)
  end

  def same_result?(attributes)
    status == attributes[:status] &&
      policy_version == attributes[:policy_version] &&
      hawl_started_on == attributes[:hawl_started_on] &&
      decimal_equal?(zakat_due, attributes[:zakat_due]) &&
      decimal_equal?(net_wealth, attributes[:net_wealth])
  end

  private
    def decimal_equal?(a, b)
      return a.nil? && b.nil? if a.nil? || b.nil?

      a.to_d.round(2) == b.to_d.round(2)
    end
end
