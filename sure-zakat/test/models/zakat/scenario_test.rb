require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

class Zakat::ScenarioTest < ActiveSupport::TestCase
  include ZakatTestHelper

  START = Date.new(2024, 1, 1)

  setup do
    zakat_setup(start_on: START)
    @family.update!(currency: "ILS")
    gold_prices!(from: START - 7.days, to: Date.current, price: 400, currency: "ILS")
    @cash = zakat_account(Depository, name: "Cash", currency: "ILS")
    @loan = zakat_account(OtherAsset, name: "Loan to Ahmad", currency: "ILS", subtype: "receivable", borrower_name: "Ahmad")
    balances!(@cash, START => 40_000)
    balances!(@loan, START => 4_000)
  end

  test "a repayment of 1,000 moves it from the receivable to cash and leaves wealth and Zakat unchanged" do
    result = nil

    assert_no_difference [ "Entry.count", "Balance.count", "Transfer.count", "Zakat::Anniversary.count" ] do
      result = scenario(kind: "receivable_repaid", amount: 1_000).call
    end

    receivable = result.changes.find { |change| change.category == "receivables" }
    cash = result.changes.find { |change| change.category == "cash" }
    assert_equal [ BigDecimal("4000"), BigDecimal("3000") ], [ receivable.before, receivable.after ]
    assert_equal [ BigDecimal("40000"), BigDecimal("41000") ], [ cash.before, cash.after ]
    assert_equal result.before.net, result.after.net
    assert_equal result.zakat_before, result.zakat_after
    assert_equal BigDecimal("4000"), @loan.reload.balances.order(:date).last.balance
  end

  test "with the deferred choice the repayment moves Zakat from deferred to payable now" do
    @loan.accountable.update!(zakat_payment_choice: "deferred")

    result = scenario(kind: "receivable_repaid", amount: 1_000).call

    assert_equal BigDecimal("100"), result.split_before.deferred
    assert_equal BigDecimal("75"), result.split_after.deferred
    assert_equal result.split_before.payable_now + 25, result.split_after.payable_now
  end

  test "paying a debt lowers cash and the debt together" do
    card = zakat_account(CreditCard, name: "Card", currency: "ILS")
    balances!(card, START => 2_000)

    result = scenario(kind: "debt_paid", amount: 500).call

    assert_equal result.before.net, result.after.net
    assert_equal [ BigDecimal("2000"), BigDecimal("1500") ], result.changes.find { |change| change.category == "credit_cards" }.then { |change| [ change.before, change.after ] }
  end

  test "a repayment larger than what is owed or with two possible borrowers is refused" do
    assert_equal :exceeds_balance, scenario(kind: "receivable_repaid", amount: 5_000).tap(&:valid?).error

    other = zakat_account(OtherAsset, name: "Loan to Sami", currency: "ILS", subtype: "receivable")
    balances!(other, START => 1_000)
    ambiguous = scenario(kind: "receivable_repaid", amount: 100)

    assert_equal :ambiguous_account, ambiguous.tap(&:valid?).error
    assert_equal 2, ambiguous.candidates.size
    assert scenario(kind: "receivable_repaid", amount: 100, account_id: other.id).valid?
  end

  private
    def scenario(kind:, amount:, account_id: nil)
      Zakat::Scenario.new(report: zakat_report, date: Date.current, kind: kind, amount: amount, account_id: account_id)
    end
end
