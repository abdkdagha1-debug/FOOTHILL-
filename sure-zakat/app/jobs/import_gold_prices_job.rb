# Keeps daily 24K gold quotes current in shekels (the nisab reference) and in
# every currency a family reports in. Quotes are shared across families, so
# this costs one provider call per currency, not per family.
class ImportGoldPricesJob < ApplicationJob
  queue_as :scheduled

  def perform
    currencies.each do |currency|
      GoldPrice.import_missing!(currency: currency, history_start: history_start)
    end
  end

  private
    def currencies
      ([ Zakat::Ledger::NISAB_REFERENCE_CURRENCY ] + Family.distinct.pluck(:currency)).compact.uniq
    end

    # Far enough back to evaluate every recorded balance.
    def history_start
      Balance.minimum(:date) || 2.years.ago.to_date
    end
end
