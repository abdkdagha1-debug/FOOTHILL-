module ZakatHelper
  RTL_LOCALES = %w[ar].freeze

  # The Zakat page flips to right-to-left in an RTL locale. Only this page's
  # content changes direction; the rest of the app's layout is left alone.
  def zakat_direction
    RTL_LOCALES.include?(I18n.locale.to_s) ? "rtl" : "ltr"
  end

  # The chart's locale for month names and amounts. Digits stay Latin, as
  # they are in the rest of the page.
  def zakat_number_locale
    "#{I18n.locale}-u-nu-latn"
  end

  # Amounts and dates keep their own left-to-right order inside RTL text.
  def zakat_ltr(content, **options)
    tag.bdi(content, dir: "ltr", **options)
  end

  def zakat_money(amount, currency)
    return t("zakat.shared.not_available") if amount.nil?

    zakat_ltr(Money.new(amount, currency).format, class: "privacy-sensitive")
  end

  def zakat_date(date)
    return t("zakat.shared.not_available") if date.nil?

    zakat_ltr(format_date(date, :long))
  end

  def zakat_hijri(date)
    return "" if date.nil?

    hijri = Zakat::HijriDate.from_date(date)
    t("zakat.shared.hijri_date", day: hijri.day, month: t("zakat.hijri_months.#{hijri.month_name}"), year: hijri.year)
  end

  # Where the user can supply what an item is missing, in the account's own
  # edit form.
  def zakat_fix_path(item)
    return nil unless item.problem?

    edit_account_path(item.account)
  end
end
