require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

# The approved policy (Mufti Faraz Adam, with the Palestinian Dar al-Ifta nisab)
# applied to each kind of holding.
class Zakat::PolicyTest < ActiveSupport::TestCase
  include ZakatTestHelper

  START = Date.new(2024, 1, 1)

  setup do
    zakat_setup(start_on: START)
    @cash = zakat_account(Depository, name: "Cash")
    balances!(@cash, START => 10_000)
  end

  test "BTC, USDT, USDC and PAXG count in full whatever the intent" do
    %w[BTC USDT USDC PAXG].each do |code|
      wallet = crypto_wallet(code, 1_000)
      item = item_for(wallet)

      assert item.included?, code
      assert_equal "crypto_counted", item.reason
      assert_equal BigDecimal("1000"), item.counted_amount
    end
    assert_equal BigDecimal("14000"), zakat_report.today.net
  end

  test "ETH counts when held for resale and not when held to use the network" do
    resale = crypto_wallet("ETH", 2_000, intent: "resale")
    network = crypto_wallet("ETH", 3_000, intent: "network_use", ticker: "CRYPTO:ETH-STAKED")

    assert_equal "crypto_resale", item_for(resale).reason
    assert item_for(resale).included?
    assert item_for(network).excluded?
    assert_equal "crypto_network_use", item_for(network).reason
    assert_equal BigDecimal("12000"), zakat_report.today.net
  end

  test "SOL without an intent and an unknown token need review instead of a guess" do
    sol = crypto_wallet("SOL", 4_000)
    token = crypto_wallet("PEPE", 500)

    assert_equal "crypto_intent_unknown", item_for(sol).reason
    assert_equal "crypto_unclassified", item_for(token).reason
    assert zakat_report.needs_review?
    assert_equal BigDecimal("10000"), zakat_report.today.net
  end

  test "a wallet mixing tokens with different rules needs review" do
    wallet = crypto_wallet("BTC", 1_000)
    add_holding(wallet, "CRYPTO:SOL")

    assert_equal "crypto_mixed", item_for(wallet).reason
  end

  test "a wallet is classified by the coins it holds on each date" do
    wallet = zakat_account(Crypto, name: "Swapped wallet")
    balances!(wallet, START => 1_000)
    add_holding(wallet, "CRYPTO:SOL", date: START)
    add_holding(wallet, "CRYPTO:SOL", date: Date.current, qty: 0)
    add_holding(wallet, "CRYPTO:BTC", date: Date.current)

    today = item_for(wallet)
    assert today.included?
    assert_equal "crypto_counted", today.reason
    assert_equal BigDecimal("1000"), today.counted_amount

    [ START, START + 30.days ].each do |date|
      earlier = item_for(wallet, date)
      assert earlier.needs_review?, date.to_s
      assert_equal "crypto_intent_unknown", earlier.reason
    end
  end

  test "before the first holdings snapshot, or with none, the wallet's intent decides" do
    late = zakat_account(Crypto, name: "Late snapshot")
    balances!(late, START => 1_000)
    add_holding(late, "CRYPTO:BTC", date: START + 30.days)
    Zakat::HoldingIntent.create!(account: late, intent: "resale", effective_on: START)

    empty = zakat_account(Crypto, name: "No holdings")
    balances!(empty, START => 1_000)
    Zakat::HoldingIntent.create!(account: empty, intent: "network_use", effective_on: START)

    assert_equal "crypto_resale", item_for(late, START).reason
    assert_equal "crypto_counted", item_for(late).reason
    assert item_for(empty).excluded?
    assert_equal "crypto_network_use", item_for(empty).reason
  end

  test "trading shares count in full and long-term shares count 25% as an estimate" do
    trading = zakat_account(Investment, name: "Trading")
    long_term = zakat_account(Investment, name: "Pension")
    balances!(trading, START => 8_000)
    balances!(long_term, START => 40_000)
    Zakat::HoldingIntent.create!(account: trading, intent: "trade", effective_on: START)
    Zakat::HoldingIntent.create!(account: long_term, intent: "long_term", effective_on: START)

    assert_equal BigDecimal("8000"), item_for(trading).counted_amount
    assert_equal "long_term_proxy", item_for(long_term).reason
    assert_equal BigDecimal("10000"), item_for(long_term).counted_amount
    assert_equal BigDecimal("28000"), zakat_report.today.net
  end

  test "a rental's principal is left out and rent already in cash counts once" do
    flat = zakat_account(Property, name: "Flat")
    balances!(flat, START => 200_000)
    Zakat::HoldingIntent.create!(account: flat, intent: "rental", effective_on: START)
    balances!(@cash, Date.new(2026, 11, 1) => 12_000)

    assert item_for(flat).excluded?
    assert_equal BigDecimal("12000"), zakat_report.today.net
  end

  test "a debt the borrower cannot repay or denies is left out; an acknowledged one counts" do
    acknowledged = zakat_account(OtherAsset, name: "Sami", subtype: "receivable", zakat_debt_status: "acknowledged")
    unable = zakat_account(OtherAsset, name: "Omar", subtype: "receivable", zakat_debt_status: "unrecoverable")
    denied = zakat_account(OtherAsset, name: "Ali", subtype: "receivable", zakat_debt_status: "denied")
    no_date = zakat_account(OtherAsset, name: "Huda", subtype: "receivable")
    [ acknowledged, unable, denied, no_date ].each { |account| balances!(account, START => 1_000) }

    assert item_for(acknowledged).included?
    assert_equal "receivable_unrecoverable", item_for(unable).reason
    assert_equal "receivable_denied", item_for(denied).reason
    assert item_for(no_date).included?, "a blank repayment date does not make a debt unrecoverable"
    assert_equal BigDecimal("12000"), zakat_report.today.net
  end

  test "a long-term loan deducts only the principal due in the coming lunar year, once" do
    loan = long_term_loan(balance: 50_000, scheduled_balance: 50_000)

    assert_equal BigDecimal("8000"), item_for(loan).counted_amount
  end

  test "an overdue amount is added to the coming year's principal and a prepayment is not counted twice" do
    behind = long_term_loan(balance: 51_000, scheduled_balance: 50_000)
    assert_equal BigDecimal("9000"), item_for(behind).counted_amount

    ahead = long_term_loan(balance: 49_000, scheduled_balance: 50_000, name: "Ahead")
    assert_equal BigDecimal("8000"), item_for(ahead).counted_amount
  end

  test "the deferred part of the Zakat is the receivables' share, and both options show when no choice is recorded" do
    deferred = zakat_account(OtherAsset, name: "Sami", subtype: "receivable", zakat_payment_choice: "deferred")
    undecided = zakat_account(OtherAsset, name: "Omar", subtype: "receivable")
    balances!(deferred, START => 4_000)
    balances!(undecided, START => 2_000)

    split = zakat_report.payment_split(Date.current, BigDecimal("400"))

    assert_equal BigDecimal("100"), split.deferred
    assert_equal BigDecimal("300"), split.payable_now
    assert_equal BigDecimal("50"), split.undecided
  end

  test "stored anniversary results keep the policy version they were computed under" do
    report = zakat_report
    report.record_anniversaries!

    assert report.calculator.anniversaries.any?
    assert @user.zakat_anniversaries.current.all? { |row| row.policy_version == Zakat::Knowledge.policy_version }
  end

  private
    def crypto_wallet(code, balance, intent: nil, ticker: "CRYPTO:#{code}")
      wallet = zakat_account(Crypto, name: "#{code} wallet")
      balances!(wallet, START => balance)
      add_holding(wallet, ticker)
      Zakat::HoldingIntent.create!(account: wallet, intent: intent, effective_on: START) if intent
      wallet
    end

    def add_holding(account, ticker, date: START, qty: 1)
      security = Security.find_or_create_by!(ticker: ticker) { |record| record.name = ticker }
      account.holdings.create!(security: security, date: date, qty: qty, price: 1, amount: qty, currency: "USD")
    end

    # A schedule whose balance after its last past payment is scheduled_balance,
    # with eight 1,000 principal payments due within the coming lunar year and
    # more after it.
    def long_term_loan(balance:, scheduled_balance:, name: "Bank loan")
      loan = zakat_account(Loan, name: name)
      balances!(loan, START => balance)
      payment = Struct.new(:date, :principal, :ending_balance)
      payments = [ payment.new(Date.current - 1.month, Money.new(1_000, "USD"), Money.new(scheduled_balance, "USD")) ] +
        (1..20).map { |n| payment.new(Date.current + (n * 40).days, Money.new(1_000, "USD"), Money.new(scheduled_balance - (n * 1_000), "USD")) }
      Loan.any_instance.stubs(:amortizable?).returns(true)
      Loan.any_instance.stubs(:amortization_schedule).returns(Struct.new(:payments).new(payments))
      loan
    end

    def item_for(account, date = Date.current)
      zakat_report.items_on(date).find { |item| item.account == account }
    end
end
