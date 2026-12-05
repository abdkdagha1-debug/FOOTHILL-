# Lending money to someone: opens a "money owed to me" account, records a
# transfer into it from the cash account the money left, and values the new
# account at the amount lent. Cash goes down and the receivable goes up by the
# same amount, so the two together are unchanged. The idempotency key makes a double submission return the first
# result instead of lending twice.
class Zakat::Lending
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :source_account_id, :string
  attribute :borrower_name, :string
  attribute :amount, :decimal
  attribute :lent_on, :date
  attribute :expected_repayment_on, :date
  attribute :idempotency_key, :string

  attr_accessor :user
  attr_reader :receivable_account

  validates :source_account_id, :borrower_name, :lent_on, :idempotency_key, presence: true
  validates :borrower_name, length: { maximum: 120 }
  validates :amount, numericality: { greater_than: 0 }
  validate :lent_on_not_in_future
  validate :expected_repayment_after_lending
  validate :source_account_is_cash

  def self.source_accounts_for(user)
    user.family.accounts.writable_by(user).visible.where(accountable_type: "Depository").alphabetically
  end

  def source_account
    @source_account ||= self.class.source_accounts_for(user).find_by(id: source_account_id)
  end

  def save
    return false unless valid?

    Account.transaction do
      # Locked so a double submission waits here and then finds the first
      # one's transfer, instead of opening a second loan account.
      source_account.lock!
      if (existing = existing_transfer)
        @receivable_account = existing.inflow_transaction.entry.account
        next
      end

      @receivable_account = user.family.accounts.create_and_sync(
        {
          name: I18n.t("zakat.receivables.account_name", borrower: borrower_name),
          balance: 0,
          currency: source_account.currency,
          owner: user,
          accountable_type: "OtherAsset",
          accountable_attributes: { subtype: "receivable", borrower_name: borrower_name, expected_repayment_on: expected_repayment_on }
        },
        opening_balance_date: lent_on - 1.day
      )

      Transfer::Creator.new(
        family: user.family,
        source_account_id: source_account.id,
        destination_account_id: @receivable_account.id,
        date: lent_on,
        amount: amount,
        idempotency_key: idempotency_key
      ).create

      Zakat::ReceivableValue.new(@receivable_account).change!(date: lent_on, delta: amount)
    end

    true
  rescue ActiveRecord::RecordInvalid, ArgumentError => e
    errors.add(:base, e.message)
    false
  end

  private
    def existing_transfer
      source_account.entries.find_by(idempotency_key: idempotency_key)&.entryable&.transfer
    end

    def lent_on_not_in_future
      errors.add(:lent_on, :in_future) if lent_on.present? && lent_on > Date.current
    end

    def expected_repayment_after_lending
      return if expected_repayment_on.blank? || lent_on.blank? || expected_repayment_on >= lent_on

      errors.add(:expected_repayment_on, :before_lending)
    end

    def source_account_is_cash
      errors.add(:source_account_id, :invalid) if source_account_id.present? && source_account.nil?
    end
end
