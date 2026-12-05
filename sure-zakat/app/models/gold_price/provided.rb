# Daily gold quotes come from Frankfurter's documented v2 API, which lists
# XAU ("Gold (Troy Ounce)") with history from 1999. A quote for XAU in a
# currency is the price of one troy ounce of fine gold; dividing by 31.1034768
# gives the price of one gram of 24K gold.
module GoldPrice::Provided
  extend ActiveSupport::Concern

  SOURCE_REFERENCE = "https://api.frankfurter.dev/v2/rates?base=XAU".freeze

  class_methods do
    def provider
      Provider::Registry.get_provider(:frankfurter)
    end

    # Fetches and stores daily quotes for a date range. Upserting on the unique
    # quote key makes a retried or overlapping import a no-op for stored days.
    def import_range!(currency:, start_date:, end_date:)
      currency = currency.to_s.upcase
      response = provider.fetch_exchange_rates(from: "XAU", to: currency, start_date: start_date, end_date: end_date)

      unless response.success?
        DebugLogEntry.capture(
          category: "gold_prices",
          level: "warn",
          message: "Gold price import failed",
          source: name,
          provider_key: "frankfurter",
          metadata: { currency: currency, start_date: start_date.to_s, end_date: end_date.to_s, error: response.error&.message }
        )
        return 0
      end

      retrieved_at = Time.current
      rows = Array(response.data).filter_map do |rate|
        next if rate.rate.to_f <= 0 || rate.date > Date.current

        {
          family_id: nil,
          quoted_on: rate.date,
          price_per_gram: price_per_gram_from_ounce(rate.rate),
          currency: currency,
          karat: GoldPrice::KARAT,
          source: "frankfurter",
          source_reference: SOURCE_REFERENCE,
          retrieved_at: retrieved_at
        }
      end
      return 0 if rows.empty?

      upsert_all(rows, unique_by: :index_gold_prices_uniqueness,
                       update_only: %i[price_per_gram retrieved_at source_reference])
      rows.size
    end

    # Imports what is missing between the latest stored provider quote and today.
    def import_missing!(currency:, history_start: 2.years.ago.to_date)
      latest = where(family_id: nil, source: "frankfurter", currency: currency.to_s.upcase).maximum(:quoted_on)
      start_date = latest ? latest + 1.day : history_start
      return 0 if start_date > Date.current

      import_range!(currency: currency, start_date: start_date, end_date: Date.current)
    end
  end
end
