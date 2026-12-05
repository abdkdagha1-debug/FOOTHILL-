# A what-if on one assessment date ("what if Ahmad repays 1,000?"), computed
# by the same rules and totals as the Zakat page. Balances are changed in
# memory only: nothing is written, so the real assessment stays as it was.
class Zakat::Scenario
  KINDS = %w[receivable_repaid debt_paid cash_change].freeze

  Change = Data.define(:account, :category, :before, :after)
  Result = Data.define(:kind, :amount, :date, :before, :after, :changes, :zakat_before, :zakat_after, :split_before, :split_after)

  attr_reader :report, :date, :kind, :amount, :error

  def initialize(report:, date:, kind:, amount:, account_id: nil)
    @report = report
    @date = date
    @kind = kind.to_s
    @amount = amount.present? ? BigDecimal(amount.to_s) : nil
    @account_id = account_id
  rescue ArgumentError
    @amount = nil
  end

  def target_account
    @target_account ||= case kind
    when "receivable_repaid" then pick(receivables)
    when "debt_paid" then pick(liabilities)
    end
  end

  def candidates
    case kind
    when "receivable_repaid" then receivables
    when "debt_paid" then liabilities
    else []
    end
  end

  def valid?
    @error = validation_error
    @error.nil?
  end

  def call
    raise ArgumentError, "invalid scenario: #{error}" unless valid?

    before_items = report.items_on(date)
    after_items = calculator.rules.items_on(date, balance_overrides: overrides)
    before = calculator.summarize(date, before_items)
    after = calculator.summarize(date, after_items)

    Result.new(
      kind: kind, amount: amount, date: date, before: before, after: after,
      changes: changes(before_items, after_items),
      zakat_before: zakat_for(before), zakat_after: zakat_for(after),
      split_before: report.payment_split(date, zakat_for(before), items: before_items),
      split_after: report.payment_split(date, zakat_for(after), items: after_items)
    )
  end

  private
    delegate :calculator, :ledger, to: :report

    def validation_error
      return :unknown_kind unless KINDS.include?(kind)
      return :invalid_amount if amount.nil? || amount.zero? || (kind != "cash_change" && amount.negative?)
      return :incomplete_day unless calculator.day_on(date)&.known?
      return :no_cash_account if cash_account.nil?

      if kind.in?(%w[receivable_repaid debt_paid])
        return :no_account if candidates.empty?
        return :ambiguous_account if target_account.nil?
        return :exceeds_balance if amount > converted_balance(target_account)
      end
      return :exceeds_balance if amount.negative? && amount.abs > converted_balance(cash_account)

      nil
    end

    def pick(accounts)
      return accounts.find { |account| account.id == @account_id } if @account_id.present? && accounts.any? { |account| account.id == @account_id }

      accounts.one? ? accounts.first : nil
    end

    def receivables
      @receivables ||= ledger.accounts.select do |account|
        account.accountable_type == "OtherAsset" && account.accountable.receivable? && ledger.balance_on(account, date).to_d.positive?
      end
    end

    def liabilities
      @liabilities ||= ledger.accounts.select do |account|
        account.accountable_type.in?(%w[Loan OtherLiability CreditCard]) && ledger.balance_on(account, date).to_d.positive?
      end
    end

    # The cash account a repayment lands in or a payment leaves from: the
    # largest counted cash balance on the date.
    def cash_account
      @cash_account ||= ledger.accounts.select { |account| account.accountable_type == "Depository" }
                              .max_by { |account| converted_balance(account) || BigDecimal("-1") }
    end

    def overrides
      delta = { "receivable_repaid" => amount, "debt_paid" => -amount, "cash_change" => amount }.fetch(kind)
      result = { cash_account.id => ledger.balance_on(cash_account, date).to_d + in_account_currency(delta, cash_account) }
      result[target_account.id] = ledger.balance_on(target_account, date).to_d - in_account_currency(amount, target_account) if target_account
      result
    end

    def converted_balance(account)
      ledger.convert(ledger.balance_on(account, date).to_d, account.currency, date)
    end

    def in_account_currency(value, account)
      return value if account.currency == ledger.currency

      rate = ledger.rate_on(account.currency, date)
      rate ? (value / rate).round(4) : value
    end

    def changes(before_items, after_items)
      after_by_account = after_items.index_by { |item| item.account.id }
      before_items.filter_map do |item|
        after = after_by_account[item.account.id]
        next if after.nil? || after.original_amount == item.original_amount

        Change.new(account: item.account, category: item.category, before: item.converted_amount, after: after.converted_amount)
      end
    end

    def zakat_for(day)
      return nil unless day.known?
      return BigDecimal("0") if day.net < day.nisab

      (day.net * Zakat::Rules::ZAKAT_RATE).round(2)
    end
end
