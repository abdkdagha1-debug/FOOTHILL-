# The approved knowledge pack (config/zakat/knowledge.yml): every rule the
# calculator applies, with the source it rests on. The breakdown page and the Zakat
# assistant cite only entries from here, so a link shown to the user always
# comes from this file, never from generated text.
module Zakat::Knowledge
  PATH = Rails.root.join("config/zakat/knowledge.yml")
  CITABLE_KINDS = %w[ruling supporting market_data convention].freeze

  Entry = Data.define(:id, :kind, :rules, :authority, :title, :url, :locator, :aliases, :summary) do
    def ruling? = kind == "ruling"
    def market_data? = kind == "market_data"

    def authority_in(locale) = localized(authority, locale)
    def title_in(locale) = localized(title, locale)
    def locator_in(locale) = localized(locator, locale)
    def summary_in(locale) = localized(summary, locale)

    # "Mufti Faraz Adam, Zakat Made Easy, PDF p. 66"
    def citation_in(locale)
      [ authority_in(locale), title_in(locale), locator_in(locale) ].compact_blank.uniq.join(locale.to_s == "ar" ? "، " : ", ")
    end

    def search_terms
      aliases.values.flatten.map { |term| Zakat::Knowledge.normalize(term) }.compact_blank
    end

    private
      def localized(value, locale)
        value[locale.to_s] || value["en"]
      end
  end

  class << self
    def policy_version
      data.fetch("policy_version")
    end

    def entries
      @entries ||= data.fetch("entries").map do |row|
        Entry.new(
          id: row.fetch("id"), kind: row.fetch("kind"), rules: Array(row["rules"]),
          authority: row.fetch("authority"), title: row.fetch("title"), url: row["url"].presence,
          locator: row.fetch("locator"), aliases: row.fetch("aliases", {}), summary: row.fetch("summary")
        ).freeze
      end.freeze
    end

    def find(id)
      entries_by_id[id.to_s]
    end

    def for_rule(rule)
      entries.select { |entry| entry.rules.include?(rule.to_s) }
    end

    # Entries whose aliases appear in the text, best match first. A compact,
    # curated corpus, so a normalized substring match is enough.
    def search(text, limit: 4)
      normalized = normalize(text)
      return [] if normalized.blank?

      scored = entries.filter_map do |entry|
        hits = entry.search_terms.count { |term| normalized.include?(term) }
        [ entry, hits ] if hits.positive?
      end
      scored.sort_by { |entry, hits| [ -hits, entries.index(entry) ] }.first(limit).map(&:first)
    end

    # Lowercases, drops Arabic diacritics and tatweel, and folds letter variants
    # (alef forms, taa marbuta, alef maqsura) so "دين إلي" matches "دين الي".
    def normalize(text)
      text.to_s.downcase
          .gsub(/[ً-ْـ]/, "")
          .tr("أإآ", "ااا").tr("ة", "ه").tr("ى", "ي")
          .gsub(/\s+/, " ").strip
    end

    private
      def data
        @data ||= YAML.safe_load_file(PATH)
      end

      def entries_by_id
        @entries_by_id ||= entries.index_by(&:id)
      end
  end
end
