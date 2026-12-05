# Turns a validated answer into the message markdown. Text is the model's (or
# the fallback's) with markup characters removed; every amount, date and
# source link is filled in here from the server's own records.
class Assistant::Zakat::Renderer
  def initialize(book:, locale:)
    @book = book
    @locale = locale.to_s
  end

  def render(composed)
    parts = composed.fetch("segments").map do |segment|
      text = @book.render(clean(segment["text"]), locale: @locale)
      links = Array(segment["source_ids"]).uniq.filter_map { |id| citation(Zakat::Knowledge.find(id)) }
      links.any? ? "#{text} #{separator} #{links.join(" · ")}" : text
    end
    parts << @book.render(clean(composed["ask_user"]), locale: @locale) if composed["ask_user"].present?
    parts.join("\n\n")
  end

  private
    def separator
      "—"
    end

    def citation(entry)
      return nil if entry.nil?

      label = entry.citation_in(@locale).tr("[]", "()")
      entry.url ? "[#{label}](#{entry.url})" : label
    end

    # Plain prose only: no headings, lists, tables, links or raw HTML.
    def clean(text)
      text.to_s.gsub(/[\[\]<>`|*_#]/, "").gsub(/\s+/, " ").strip
    end
end
