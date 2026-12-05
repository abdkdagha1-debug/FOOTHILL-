require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

class Zakat::LendingTest < ActiveSupport::TestCase
  include ZakatTestHelper

  setup do
    zakat_setup(start_on: Date.new(2026, 1, 1))
    @cash = zakat_account(Depository, name: "Cash")
    @key = SecureRandom.uuid
  end

  test "lending moves money into a new money-owed-to-me account valued at the amount" do
    lending = build_lending

    assert lending.save
    receivable = lending.receivable_account

    assert receivable.accountable.receivable?
    assert_equal "Sami", receivable.accountable.borrower_name
    assert_equal BigDecimal("1000"), Zakat::ReceivableValue.new(receivable).current
    assert_equal 1, Transfer.joins(inflow_transaction: :entry).where(entries: { account_id: receivable.id }).count
  end

  test "submitting the same lending twice records it once" do
    assert build_lending.save

    assert_no_difference [ "Account.count", "Transfer.count", "Valuation.count" ] do
      assert build_lending.save
    end
  end

  test "partial repayments lower what is owed from their date on" do
    lending = build_lending
    lending.save
    receivable = lending.receivable_account

    assert repayment(receivable, amount: 300, repaid_on: Date.new(2026, 11, 10)).save
    assert repayment(receivable, amount: 200, repaid_on: Date.new(2026, 11, 20)).save

    value = Zakat::ReceivableValue.new(receivable)
    assert_equal BigDecimal("1000"), value.on(Date.new(2026, 11, 5))
    assert_equal BigDecimal("700"), value.on(Date.new(2026, 11, 15))
    assert_equal BigDecimal("500"), value.current
  end

  test "a backdated repayment also lowers later amounts" do
    lending = build_lending
    lending.save
    receivable = lending.receivable_account
    repayment(receivable, amount: 300, repaid_on: Date.new(2026, 11, 20)).save

    assert repayment(receivable, amount: 100, repaid_on: Date.new(2026, 11, 10)).save

    value = Zakat::ReceivableValue.new(receivable)
    assert_equal BigDecimal("900"), value.on(Date.new(2026, 11, 15))
    assert_equal BigDecimal("600"), value.current
  end

  test "a repayment can't be more than is owed" do
    lending = build_lending
    lending.save
    over = repayment(lending.receivable_account, amount: 1_000.01, repaid_on: Date.current)

    assert_not over.save
    assert over.errors.added?(:amount, :exceeds_outstanding)
  end

  test "submitting the same repayment twice records it once" do
    lending = build_lending
    lending.save
    key = SecureRandom.uuid

    assert repayment(lending.receivable_account, amount: 600, repaid_on: Date.current, key: key).save
    assert_no_difference [ "Transfer.count" ] do
      assert repayment(lending.receivable_account, amount: 600, repaid_on: Date.current, key: key).save
    end
    assert_equal BigDecimal("400"), Zakat::ReceivableValue.new(lending.receivable_account).current
  end

  test "money can only be lent from a cash account the user can edit" do
    other_family_account = accounts(:depository)
    lending = build_lending(source_account_id: other_family_account.id)

    assert_not lending.save
    assert lending.errors.added?(:source_account_id, :invalid)
  end

  test "the lending date can't be in the future" do
    lending = build_lending(lent_on: Date.current + 1.day)

    assert_not lending.save
    assert lending.errors.added?(:lent_on, :in_future)
  end

  private
    def build_lending(**overrides)
      Zakat::Lending.new({
        user: @user, source_account_id: @cash.id, borrower_name: "Sami", amount: 1_000,
        lent_on: Date.new(2026, 11, 1), idempotency_key: @key
      }.merge(overrides))
    end

    def repayment(receivable, amount:, repaid_on:, key: SecureRandom.uuid)
      Zakat::Repayment.new(user: @user, receivable_account: receivable, destination_account_id: @cash.id,
                           amount: amount, repaid_on: repaid_on, idempotency_key: key)
    end
end
