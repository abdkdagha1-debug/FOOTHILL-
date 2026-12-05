# The minimal, read-only view of one assessment that Claude receives for a
# personal question: totals, the rule applied to each item and its amount, by
# opaque id. No account names, payees, memos or transactions leave the server.
class Assistant::Zakat::Facts
  attr_reader :report, :date, :book

  def initialize(report:, date:, book:)
    @report = report
    @date = date
    @book = book
  end

  def day
    @day ||= report.calculator.day_on(date)
  end

  def items
    @items ||= report.items_on(date)
  end

  def zakat
    return report.headline_zakat if date == report.assessment_date
    return nil unless day&.known? && day.at_or_above_nisab?

    (day.net * report.zakat_rate).round(2)
  end

  def status
    date == report.assessment_date ? report.status.to_s : "estimate"
  end

  def to_h
    nisab = report.nisab_details_on(date)
    split = report.payment_split(date, zakat, items: items)

    {
      policy_version: report.policy_version,
      assessment_date: book.date(date),
      status: status,
      hawl_calendar: report.calendar.name,
      zakat_rate: report.calendar.percent,
      complete: day&.known? || false,
      missing_categories: day&.missing_categories || [],
      needs_review: items.any?(&:needs_review?),
      hawl_started_on: book.date(report.hawl_started_on),
      next_anniversary_on: book.date(report.next_anniversary_on),
      due_anniversary_on: book.date(report.due_anniversary&.anniversary_on),
      net_wealth: book.amount(day&.net),
      gross_assets: book.amount(day&.gross_assets),
      deductions: book.amount(day&.deductions),
      nisab: book.amount(day&.nisab),
      gold_price_per_gram: book.amount(nisab && nisab[:amount] / Zakat::Ledger::NISAB_GRAMS),
      gold_price_source: nisab && nisab[:quote].source,
      gold_price_quoted_on: book.date(nisab && nisab[:quote].quoted_on),
      zakat: book.amount(zakat),
      payment: payment_facts(split),
      items: items.each_with_index.map { |item, index| item_facts(item, index) }
    }
  end

  private
    # Only when part of the amount is on money owed to the user.
    def payment_facts(split)
      return nil if split.nil? || (split.deferred.zero? && split.undecided.zero?)

      {
        deferred: book.amount(split.deferred.nonzero?),
        payable_now: book.amount(split.payable_now),
        undecided_receivables_zakat: book.amount(split.undecided.nonzero?)
      }.compact
    end

    def item_facts(item, index)
      {
        ref: "I#{index + 1}",
        account_type: item.account.accountable_type,
        category: item.category,
        treatment: item.treatment.to_s,
        reason: item.reason,
        rule: item.rule,
        source_ids: Zakat::Knowledge.for_rule(item.rule).map(&:id),
        value: book.amount(item.converted_amount),
        counted: book.amount(item.counted_amount),
        original_currency: item.original_currency
      }
    end
end
