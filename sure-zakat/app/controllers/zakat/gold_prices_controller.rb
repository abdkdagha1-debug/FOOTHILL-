# A dated gold price the user observed themselves, for a day the provider has
# no quote for. It belongs to the user's family and records where it came from.
class Zakat::GoldPricesController < Zakat::BaseController
  def new
    @gold_price = Current.family.gold_prices.new(
      quoted_on: Zakat::Timeline::Filter.parse_date(params[:quoted_on]) || Date.current,
      currency: Zakat::Ledger::NISAB_REFERENCE_CURRENCY,
      karat: GoldPrice::KARAT
    )
  end

  def create
    @gold_price = Current.family.gold_prices.find_or_initialize_by(
      source: "manual",
      currency: quote_currency,
      karat: GoldPrice::KARAT,
      quoted_on: gold_price_params[:quoted_on]
    )
    @gold_price.assign_attributes(
      price_per_gram: gold_price_params[:price_per_gram],
      source_reference: gold_price_params[:source_reference],
      retrieved_at: Time.current
    )

    if @gold_price.save
      redirect_to_zakat(t(".saved"))
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    # Quotes are kept only in the currencies the nisab is worked out from.
    def quote_currency
      currency = gold_price_params[:currency].to_s.upcase
      [ Zakat::Ledger::NISAB_REFERENCE_CURRENCY, Current.family.currency ].include?(currency) ? currency : Zakat::Ledger::NISAB_REFERENCE_CURRENCY
    end

    def gold_price_params
      params.require(:gold_price).permit(:quoted_on, :price_per_gram, :currency, :source_reference)
    end
end
