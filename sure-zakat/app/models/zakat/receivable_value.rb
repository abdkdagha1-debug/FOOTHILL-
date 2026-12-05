# The amount still owed on a "money owed to me" account. Other assets are
# valued by their valuations, not by the transactions in them, so a loan or a
# repayment also moves the valuation on its date and every later one by the
# same amount. Net worth then stays level across a loan, and the history
# shows what was outstanding on each day.
class Zakat::ReceivableValue
  attr_reader :account

  def initialize(account)
    @account = account
  end

  def on(date)
    valuation_entries.select { |entry| entry.date <= date }.max_by(&:date)&.amount.to_d
  end

  def current
    on(Date.current)
  end

  # The most that can be repaid on `date` without the amount owed going
  # below zero on that day or any later one.
  def repayable_on(date)
    later = valuation_entries.select { |entry| entry.date > date }.map { |entry| entry.amount.to_d }
    ([ on(date) ] + later).min
  end

  def change!(date:, delta:)
    later = valuation_entries.select { |entry| entry.date > date }
    on_date = valuation_entries.find { |entry| entry.date == date }
    new_amount = on(date) + delta

    result = if on_date
      account.update_reconciliation(on_date, balance: new_amount, date: date)
    else
      account.create_reconciliation(balance: new_amount, date: date)
    end
    raise ActiveRecord::RecordInvalid.new(account) unless result.success?

    later.each do |entry|
      result = account.update_reconciliation(entry, balance: entry.amount + delta, date: entry.date)
      raise ActiveRecord::RecordInvalid.new(account) unless result.success?
    end
    @valuation_entries = nil
  end

  private
    def valuation_entries
      @valuation_entries ||= account.entries.valuations.order(:date).to_a
    end
end
