# Paying a hawl's Zakat: an expense from a cash account on the day it was
# paid, so the account and every later hawl see the money leave. The hawl
# remembers its payment in the user's preferences. The idempotency key makes
# a double submission return the first entry instead of paying twice.
class Zakat::Payment
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :account_id, :string
  attribute :amount, :decimal
  attribute :paid_on, :date
  attribute :hawl_started_on, :date
  attribute :idempotency_key, :string

  attr_accessor :user
  attr_reader :entry

  validates :account_id, :paid_on, :hawl_started_on, :idempotency_key, presence: true
  validates :amount, numericality: { greater_than: 0 }
  validate :paid_on_not_in_future
  validate :account_is_cash

  def self.accounts_for(user)
    Zakat::Lending.source_accounts_for(user)
  end

  def account
    @account ||= self.class.accounts_for(user).find_by(id: account_id)
  end

  def save
    return false unless valid?

    Account.transaction do
      account.lock!
      @entry = account.entries.find_by(idempotency_key: idempotency_key) || account.entries.create!(
        name: I18n.t("zakat.payments.entry_name"), date: paid_on, amount: amount, currency: account.currency,
        idempotency_key: idempotency_key, entryable: Transaction.new
      )
      user.record_zakat_payment(hawl_started_on, @entry)
    end
    @entry.sync_account_later
    true
  rescue ActiveRecord::RecordInvalid => e
    errors.add(:base, e.message)
    false
  end

  private
    def paid_on_not_in_future
      errors.add(:paid_on, :in_future) if paid_on.present? && paid_on > Date.current
    end

    def account_is_cash
      errors.add(:account_id, :invalid) if account_id.present? && account.nil?
    end
end
