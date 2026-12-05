# Issues opaque ids ({{A1}}, {{D1}}) for the amounts and dates Claude may
# mention, so generated text never carries a figure of its own: the server
# swaps each id for the formatted value when it renders the answer.
class Assistant::Zakat::AmountBook
  PLACEHOLDER = /\{\{\s*([AD]\d+)\s*\}\}/

  attr_reader :currency

  def initialize(currency:)
    @currency = currency
    @values = {}
  end

  def amount(value)
    return nil if value.nil?

    issue("A", Money.new(value.to_d.round(2), currency))
  end

  def date(value)
    return nil if value.nil?

    issue("D", value.to_date)
  end

  def known?(id)
    @values.key?(id)
  end

  def value(id)
    @values[id]
  end

  def ids
    @values.keys
  end

  # Money and dates isolated with FSI/PDI so they keep their order inside
  # right-to-left text (markdown drops a <bdi> tag).
  def render(text, locale:)
    text.gsub(PLACEHOLDER) do
      value = @values[Regexp.last_match(1)]
      formatted = value.is_a?(Money) ? value.format : I18n.l(value, format: :long, locale: locale)
      "⁨#{formatted}⁩"
    end
  end

  private
    def issue(prefix, value)
      existing = @values.find { |id, stored| id.start_with?(prefix) && stored == value }&.first
      return existing if existing

      id = "#{prefix}#{@values.keys.count { |key| key.start_with?(prefix) } + 1}"
      @values[id] = value
      id
    end
end
