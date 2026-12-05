# The holding-intent fields on the investment, property and crypto forms. Saving a
# different intent adds a dated Zakat::HoldingIntent row instead of changing
# the old one, so an assessment for an earlier date keeps its treatment.
module Account::HoldingIntentable
  extend ActiveSupport::Concern

  included do
    attr_writer :zakat_intent
    attr_accessor :zakat_intent_effective_on

    validates :zakat_intent, inclusion: { in: ->(account) { Zakat::HoldingIntent.intents_for(account.accountable_type) } }, allow_blank: true
    validate :zakat_intent_effective_on_valid
    after_save :record_zakat_intent
  end

  def supports_holding_intent?
    Zakat::HoldingIntent::ACCOUNTABLE_TYPES.include?(accountable_type)
  end

  def holding_intent_on(date = Date.current)
    zakat_holding_intents.select { |intent| intent.effective_on <= date }.max_by(&:effective_on)
  end

  def zakat_intent_options
    Zakat::HoldingIntent.intents_for(accountable_type)
  end

  def zakat_intent
    @zakat_intent.nil? ? holding_intent_on&.intent : @zakat_intent
  end

  private
    def parsed_zakat_intent_effective_on
      value = zakat_intent_effective_on
      return value if value.is_a?(Date)
      return nil if value.blank?

      Date.iso8601(value.to_s)
    rescue Date::Error
      :invalid
    end

    def zakat_intent_effective_on_valid
      date = parsed_zakat_intent_effective_on
      return if date.nil?

      errors.add(:zakat_intent_effective_on, :invalid) if date == :invalid || date > Date.current
    end

    def record_zakat_intent
      return if @zakat_intent.blank? || !supports_holding_intent?

      effective_on = parsed_zakat_intent_effective_on || Date.current
      return if holding_intent_on(effective_on)&.intent == @zakat_intent

      intent = zakat_holding_intents.find_or_initialize_by(effective_on: effective_on)
      intent.update!(intent: @zakat_intent)
      zakat_holding_intents.reset
    end
end
