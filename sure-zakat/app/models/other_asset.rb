class OtherAsset < ApplicationRecord
  include Accountable

  # Gold and silver count toward Zakat at the account's recorded value; a
  # receivable is money the user lent, counted by its outstanding principal.
  SUBTYPES = {
    "gold" => { short: "Gold", long: "Gold" },
    "silver" => { short: "Silver", long: "Silver" },
    "receivable" => { short: "Money owed to me", long: "Money owed to me" }
  }.freeze

  # Pay the Zakat on a receivable every year, or defer it until collected.
  ZAKAT_PAYMENT_CHOICES = %w[annual deferred].freeze
  # A debt the borrower denies, or cannot repay despite acknowledging it, is
  # left out of the assessment.
  ZAKAT_DEBT_STATUSES = %w[acknowledged unrecoverable denied].freeze

  validates :zakat_payment_choice, inclusion: { in: ZAKAT_PAYMENT_CHOICES }, allow_blank: true
  validates :zakat_debt_status, inclusion: { in: ZAKAT_DEBT_STATUSES }, allow_blank: true
  validates :borrower_name, length: { maximum: 120 }

  def receivable?
    subtype == "receivable"
  end

  def zakat_recoverable?
    zakat_debt_status.blank? || zakat_debt_status == "acknowledged"
  end

  def zakat_deferred?
    zakat_payment_choice == "deferred"
  end

  def precious_metal?
    subtype.in?(%w[gold silver])
  end

  class << self
    def color
      "#12B76A"
    end

    def icon
      "plus"
    end

    def classification
      "asset"
    end
  end
end
