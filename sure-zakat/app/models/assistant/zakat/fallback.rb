# Deterministic answers built only from the knowledge pack and the
# assessment facts, used when a generated answer cannot be verified and for
# replies that need no wording from the model (clarifying a scenario).
class Assistant::Zakat::Fallback
  def initialize(locale:)
    @locale = locale
  end

  def general(entries)
    return unsettled if entries.empty?

    { "segments" => entries.first(2).map { |entry| { "text" => entry.summary_in(@locale), "source_ids" => [ entry.id ] } } }
  end

  def unsettled
    { "segments" => [ { "text" => t("not_settled"), "source_ids" => [], "unsettled" => true } ] }
  end

  def personal(facts)
    segments = [ status_segment(facts) ]
    if facts[:nisab]
      manual = facts[:gold_price_source] == "manual"
      segments << { "text" => t(manual ? "nisab_manual" : "nisab", nisab: ph(facts[:nisab]), price: ph(facts[:gold_price_per_gram])),
                    "source_ids" => manual ? %w[nisab] : %w[nisab gold_price_spot] }
    end
    segments << payment_segment(facts[:payment]) if facts.dig(:payment, :deferred)
    segments << undecided_segment(facts[:payment]) if facts.dig(:payment, :undecided_receivables_zakat)
    segments << review_segment(facts) if facts[:needs_review]
    { "segments" => segments.compact }
  end

  def scenario(facts)
    segments = [
      { "text" => t("scenario.#{facts[:kind]}", amount: ph(facts[:amount])) + " " +
                  facts[:changes].map { |change| t("scenario.change", category: category(change[:category]), before: ph(change[:before]), after: ph(change[:after])) }.join(" "),
        "source_ids" => facts[:source_ids] },
      { "text" => t("scenario.totals", net_before: ph(facts[:net_before]), net_after: ph(facts[:net_after]),
                    zakat_before: ph(facts[:zakat_before]), zakat_after: ph(facts[:zakat_after])),
        "source_ids" => %w[hawl nisab] }
    ]
    if facts[:deferred_before] && facts[:deferred_before] != facts[:deferred_after]
      segments << { "text" => t("scenario.deferred", before: ph(facts[:deferred_before]), after: ph(facts[:deferred_after]),
                                now_before: ph(facts[:payable_now_before]), now_after: ph(facts[:payable_now_after])),
                    "source_ids" => %w[receivables] }
    end
    segments << { "text" => t("scenario.nothing_saved"), "source_ids" => facts[:source_ids] }
    { "segments" => segments }
  end

  def clarify(error, names: [])
    text = t("clarify.#{error}", names: names.join(@locale.to_s == "ar" ? "، " : ", "))
    { "segments" => [ { "text" => text, "source_ids" => [], "unsettled" => true } ] }
  end

  private
    def status_segment(facts)
      key = facts[:complete] || facts[:status] == "due" ? facts[:status] : "insufficient_data"
      {
        "text" => t("status.#{key}", rate: facts[:zakat_rate] || Zakat::HawlCalendar.for(nil).percent, zakat: ph(facts[:zakat]), net: ph(facts[:net_wealth]), nisab: ph(facts[:nisab]),
                                      date: ph(facts[:due_anniversary_on] || facts[:assessment_date]), next: ph(facts[:next_anniversary_on])),
        "source_ids" => %w[hawl nisab] + (facts[:hawl_calendar] == "gregorian" ? %w[gregorian_hawl] : [])
      }
    end

    def payment_segment(payment)
      { "text" => t("payment", deferred: ph(payment[:deferred]), now: ph(payment[:payable_now])), "source_ids" => %w[receivables] }
    end

    def undecided_segment(payment)
      { "text" => t("undecided", amount: ph(payment[:undecided_receivables_zakat])), "source_ids" => %w[receivables] }
    end

    def review_segment(facts)
      sources = facts[:items].select { |item| item[:treatment] == "needs_review" }.flat_map { |item| item[:source_ids] }.uniq
      { "text" => t("review"), "source_ids" => sources.presence || %w[personal_assets] }
    end

    def category(key)
      I18n.t("zakat.assistant.categories.#{key}", locale: @locale, default: key.to_s.humanize)
    end

    def ph(id)
      id ? "{{#{id}}}" : I18n.t("zakat.shared.not_available", locale: @locale)
    end

    def t(key, **options)
      I18n.t("zakat.assistant.fallback.#{key}", **options, locale: @locale)
    end
end
