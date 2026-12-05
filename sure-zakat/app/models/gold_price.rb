# The price of one gram of 24K gold in a currency, as quoted on a date.
#
# Provider quotes (family_id nil) are shared by every family. A user-supplied
# observation belongs to the family that entered it and records its provenance,
# so one household's entry never changes another household's nisab.
class GoldPrice < ApplicationRecord
  include Provided

  KARAT = 24
  TROY_OUNCE_GRAMS = BigDecimal("31.1034768")
  SOURCES = %w[frankfurter manual].freeze

  # A quote counts for the days after it only while markets are closed
  # (weekends, holidays). Older quotes leave a gap rather than prove a threshold.
  MAX_QUOTE_AGE_DAYS = 4

  belongs_to :family, optional: true

  validates :quoted_on, :currency, :source, :retrieved_at, presence: true
  validates :price_per_gram, numericality: { greater_than: 0 }
  validates :karat, inclusion: { in: [ KARAT ] }
  validates :source, inclusion: { in: SOURCES }
  validates :family, presence: true, if: :manual?
  validates :source_reference, presence: true, if: :manual?
  validate :quoted_on_not_in_future

  scope :visible_to, ->(family) { where(family_id: [ nil, family.id ]) }
  scope :chronological, -> { order(:quoted_on) }

  def manual?
    source == "manual"
  end

  def price_per_gram_money
    Money.new(price_per_gram, currency)
  end

  def self.price_per_gram_from_ounce(ounce_price)
    (BigDecimal(ounce_price.to_s) / TROY_OUNCE_GRAMS).round(4)
  end

  private
    def quoted_on_not_in_future
      return if quoted_on.blank? || quoted_on <= Date.current

      errors.add(:quoted_on, :in_future)
    end
end
