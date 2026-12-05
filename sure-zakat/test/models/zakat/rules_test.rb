require "test_helper"
require Rails.root.join("test/support/zakat_test_helper").to_s

class Zakat::RulesTest < ActiveSupport::TestCase
  include ZakatTestHelper

  START = Date.new(2024, 1, 1)

  setup do
    zakat_setup(start_on: START)
    @cash = zakat_account(Depository, name: "Cash")
    balances!(@cash, START => 10_000)
  end

  test "rental property is left out; its income counts once, through cash" do
    property = zakat_account(Property, name: "Flat")
    balances!(property, START => 300_000)
    Zakat::HoldingIntent.create!(account: property, intent: "rental", effective_on: START)

    item = item_for(property)

    assert item.excluded?
    assert_equal "held_for_rental", item.reason
    assert_equal BigDecimal("10000"), zakat_report.today.net
  end

  test "property held for trade counts at its value" do
    property = zakat_account(Property, name: "Plot")
    balances!(property, START => 50_000)
    Zakat::HoldingIntent.create!(account: property, intent: "trade", effective_on: START)

    assert item_for(property).included?
    assert_equal BigDecimal("60000"), zakat_report.today.net
  end

  test "an investment without an intent needs review and is not counted" do
    investment = zakat_account(Investment, name: "Brokerage")
    balances!(investment, START => 40_000)

    report = zakat_report

    assert item_for(investment).needs_review?
    assert report.needs_review?
    assert_equal BigDecimal("10000"), report.today.net
  end

  test "a changed intent applies from its date and leaves earlier dates as they were" do
    investment = zakat_account(Investment, name: "Brokerage")
    balances!(investment, START => 40_000)
    investment.update!(zakat_intent: "trade", zakat_intent_effective_on: START.iso8601)
    investment.update!(zakat_intent: "long_term", zakat_intent_effective_on: "2025-01-01")

    report = zakat_report

    assert_equal [ "trade", "long_term" ], investment.zakat_holding_intents.order(:effective_on).pluck(:intent)
    assert_equal BigDecimal("40000"), report.items_on(Date.new(2024, 6, 1)).find { |item| item.account == investment }.counted_amount
    assert_equal BigDecimal("10000"), report.items_on(Date.new(2025, 6, 1)).find { |item| item.account == investment }.counted_amount
  end

  test "an intent date in the future is rejected" do
    investment = zakat_account(Investment, name: "Brokerage")

    assert_not investment.update(zakat_intent: "trade", zakat_intent_effective_on: (Date.current + 1.day).iso8601)
    assert investment.errors.added?(:zakat_intent_effective_on, :invalid)
  end

  test "a vehicle is not counted and an unidentified crypto wallet needs review" do
    crypto = zakat_account(Crypto, name: "Wallet")
    car = zakat_account(Vehicle, name: "Car")
    balances!(crypto, START => 5_000)
    balances!(car, START => 20_000)

    assert_equal "crypto_unclassified", item_for(crypto).reason
    assert item_for(crypto).needs_review?
    assert_equal "personal_use", item_for(car).reason
    assert_equal BigDecimal("10000"), zakat_report.today.net
  end

  test "gold, silver and money owed to me count; other assets do not" do
    gold = zakat_account(OtherAsset, name: "Gold", subtype: "gold")
    receivable = zakat_account(OtherAsset, name: "Loan to Sami", subtype: "receivable", borrower_name: "Sami")
    painting = zakat_account(OtherAsset, name: "Painting")
    balances!(gold, START => 3_000)
    balances!(receivable, START => 2_000)
    balances!(painting, START => 9_000)

    assert_equal "precious_metals", item_for(gold).category
    assert_equal "receivables", item_for(receivable).category
    assert item_for(painting).excluded?
    assert_equal BigDecimal("15000"), zakat_report.today.net
  end

  test "a credit card is deducted in full" do
    card = zakat_account(CreditCard, name: "Card")
    balances!(card, START => 1_200)

    assert_equal BigDecimal("1200"), item_for(card).counted_amount
    assert_equal BigDecimal("8800"), zakat_report.today.net
  end

  test "only installments due within the coming lunar year are deducted from a debt" do
    debt = zakat_account(OtherLiability, name: "Family loan", monthly_installment: 500)
    balances!(debt, START => 20_000)

    # A lunar year is 354 or 355 days: eleven monthly installments fall in it.
    assert_equal BigDecimal("5500"), item_for(debt).counted_amount
  end

  test "the installment deduction never exceeds what is owed" do
    debt = zakat_account(OtherLiability, name: "Small debt", monthly_installment: 500)
    balances!(debt, START => 1_200)

    assert_equal BigDecimal("1200"), item_for(debt).counted_amount
  end

  test "a balance in another currency without an exchange rate is missing data" do
    euro = zakat_account(Depository, name: "Euro account", currency: "EUR")
    balances!(euro, START => 1_000)
    ExchangeRate.where(from_currency: "EUR", to_currency: "USD").delete_all
    ExchangeRate.where(from_currency: "USD", to_currency: "EUR").delete_all

    item = item_for(euro)

    assert item.missing_data?
    assert_equal "exchange_rate_missing", item.reason
  end

  test "a balance in another currency is converted with that day's rate" do
    euro = zakat_account(Depository, name: "Euro account", currency: "EUR")
    balances!(euro, START => 1_000)
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: Date.current, rate: 1.1)

    item = item_for(euro)

    assert_equal BigDecimal("1100"), item.converted_amount
    assert_equal BigDecimal("1.1"), item.rate
  end

  private
    def item_for(account, date: Date.current)
      zakat_report.items_on(date).find { |item| item.account == account }
    end
end
