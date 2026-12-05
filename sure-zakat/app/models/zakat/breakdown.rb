# One day's items arranged for the breakdown page: what counted, grouped by
# kind of asset, then what was deducted. Items that add nothing to the total
# (left out, waiting for a decision, or zero) are not listed.
class Zakat::Breakdown
  Section = Data.define(:category, :items, :total) do
    def deduction? = Zakat::Rules::DEDUCTION_CATEGORIES.include?(category)
    def icon = ICONS.fetch(category, "circle-dollar-sign")
    def rule = items.first.rule
  end

  ICONS = {
    "cash" => "banknote", "trade_investments" => "trending-up", "long_term_investments" => "piggy-bank",
    "trade_property" => "building-2", "precious_metals" => "gem", "receivables" => "handshake",
    "crypto" => "bitcoin", "credit_cards" => "credit-card", "loans" => "landmark", "other_liabilities" => "receipt"
  }.freeze

  def initialize(items)
    @items = items.select { |item| (item.included? || item.deducted?) && item.counted_amount.to_d.nonzero? }
  end

  def asset_sections = sections(Zakat::Rules::ASSET_CATEGORIES, &:included?)
  def deduction_sections = sections(Zakat::Rules::DEDUCTION_CATEGORIES, &:deducted?)

  # Each foreign currency behind a listed amount, with the rate used that day.
  def exchange_rates
    @items.select(&:rate).map { |item| [ item.original_currency, item.rate ] }.uniq(&:first).sort_by(&:first)
  end

  # The whole-number percentage of an account's value that counted, when only
  # part of it did (long-term shares, the coming year's loan installments).
  def partial_share(item)
    return nil if item.converted_amount.blank? || item.converted_amount.zero?

    share = (item.counted_amount.to_d.abs / item.converted_amount.to_d.abs * 100).round
    share < 100 ? share : nil
  end

  private
    def sections(categories, &keep)
      grouped = @items.select(&keep).group_by(&:category)
      categories.filter_map do |category|
        items = grouped[category] or next
        Section.new(category: category, items: items.sort_by { |item| -item.counted_amount.to_d }, total: items.sum { |item| item.counted_amount.to_d })
      end
    end
end
