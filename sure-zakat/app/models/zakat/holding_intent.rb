# Why an investment, property or crypto account is held, from `effective_on`
# onward. A change of intent adds a row, so an assessment on an earlier date
# still finds the intent that applied then.
class Zakat::HoldingIntent < ApplicationRecord
  self.table_name = "zakat_holding_intents"

  INTENTS_BY_TYPE = {
    "Investment" => %w[trade long_term],
    "Property" => %w[trade rental],
    "Crypto" => %w[resale network_use]
  }.freeze
  INTENTS = INTENTS_BY_TYPE.values.flatten.uniq.freeze
  ACCOUNTABLE_TYPES = INTENTS_BY_TYPE.keys.freeze

  belongs_to :account

  validates :intent, inclusion: { in: INTENTS }
  validates :effective_on, presence: true, uniqueness: { scope: :account_id }
  validate :intent_fits_account
  validate :effective_on_not_in_future

  scope :chronological, -> { order(:effective_on) }

  def self.intents_for(accountable_type)
    INTENTS_BY_TYPE.fetch(accountable_type, [])
  end

  def trade? = intent == "trade"
  def rental? = intent == "rental"
  def long_term? = intent == "long_term"
  def resale? = intent == "resale"
  def network_use? = intent == "network_use"

  private
    def intent_fits_account
      return if account.nil?
      return errors.add(:account, :unsupported_for_holding_intent) unless ACCOUNTABLE_TYPES.include?(account.accountable_type)

      errors.add(:intent, :inclusion) unless self.class.intents_for(account.accountable_type).include?(intent)
    end

    def effective_on_not_in_future
      return if effective_on.blank? || effective_on <= Date.current

      errors.add(:effective_on, :in_future)
    end
end
