# The Zakat pages can be switched between Arabic and English from the page
# itself, whatever the app's own language is. The choice is kept in the
# session so the breakdown and the modals follow the page.
module ZakatLocalizable
  extend ActiveSupport::Concern

  LOCALES = %w[en ar].freeze

  included do
    around_action :switch_zakat_locale
    helper_method :zakat_locale_toggle
  end

  private
    def switch_zakat_locale(&action)
      session[:zakat_locale] = params[:zakat_locale] if LOCALES.include?(params[:zakat_locale])

      locale = session[:zakat_locale]
      locale.present? ? I18n.with_locale(locale, &action) : action.call
    end

    # The language the toggle offers: the one the page is not in.
    def zakat_locale_toggle
      I18n.locale.to_s == "ar" ? "en" : "ar"
    end
end
