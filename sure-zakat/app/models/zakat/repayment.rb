# A borrower paying back part or all of a loan: a transfer from the "money
# owed to me" account to the cash account that received it, and a matching
# drop in what is owed from that date on. It can never be repaid beyond what
# is outstanding.
class Zakat::Repayment
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :destination_account_id, :string
  attribute :amount, :decimal
  attribute :repaid_on, :date
  attribute :idempotency_key, :string

  attr_accessor :user, :receivable_account

  validates :destination_account_id, :repaid_on, :idempotency_key, presence: true
  validates :amount, numericality: { greater_than: 0 }
  validate :repaid_on_not_in_future
  validate :not_more_than_outstanding
  validate :destination_is_cash

  def destination_account
    @destination_account ||= Zakat::Lending.source_accounts_for(user).find_by(id: destination_account_id)
  end

  def outstanding
    receivable_value.current
  end

  def save
    return false unless valid?

    Account.transaction do
      # Locked so a double submission waits here and then finds the first
      # one's transfer, instead of lowering the amount owed twice.
      receivable_account.lock!
      next if already_recorded?

      Transfer::Creator.new(
        family: user.family,
        source_account_id: receivable_account.id,
        destination_account_id: destination_account.id,
        date: repaid_on,
        amount: amount,
        idempotency_key: idempotency_key
      ).create

      receivable_value.change!(date: repaid_on, delta: -amount)
    end
    true
  rescue ActiveRecord::RecordInvalid, ArgumentError => e
    errors.add(:base, e.message)
    false
  end

  private
    def repaid_on_not_in_future
      errors.add(:repaid_on, :in_future) if repaid_on.present? && repaid_on > Date.current
    end

    # A retried submission of an already-recorded repayment is not "more than
    # outstanding": Transfer::Creator returns the original transfer for it.
    def not_more_than_outstanding
      return if amount.blank? || repaid_on.blank? || receivable_account.nil?
      return if already_recorded?

      errors.add(:amount, :exceeds_outstanding) if amount > receivable_value.repayable_on(repaid_on)
    end

    def already_recorded?
      receivable_account.entries.exists?(idempotency_key: idempotency_key)
    end

    def receivable_value
      @receivable_value ||= Zakat::ReceivableValue.new(receivable_account)
    end

    def destination_is_cash
      errors.add(:destination_account_id, :invalid) if destination_account_id.present? && destination_account.nil?
    end
end
