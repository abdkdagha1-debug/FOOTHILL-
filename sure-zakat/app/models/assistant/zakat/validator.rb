# Checks a composed answer before anyone sees it: each claim cites an entry
# approved for this answer, money and dates appear only as issued ids, and
# the text carries no links, markup or figures of its own.
class Assistant::Zakat::Validator
  MAX_SEGMENTS = 8
  MAX_SEGMENT_LENGTH = 900
  # Figures the approved entries themselves state (2.5%, 2.577%, 85 g, 24K, 25%, 12 months).
  ALLOWED_NUMBERS = %w[2.5 2,5 2.577 2,577 85 24 25 12].freeze
  ARABIC_DIGITS = "٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹".freeze

  attr_reader :errors

  def initialize(composed, allowed_source_ids:, book:)
    @composed = composed
    @allowed_source_ids = allowed_source_ids
    @book = book
    @errors = []
  end

  def valid?
    @errors = []
    segments = @composed["segments"]
    return fail!("segments missing") unless segments.is_a?(Array) && segments.any?
    return fail!("too many segments") if segments.size > MAX_SEGMENTS

    segments.each_with_index { |segment, index| check_segment(segment, index) }
    check_text(@composed["ask_user"], "ask_user") if @composed["ask_user"].present?
    @errors.empty?
  end

  private
    def check_segment(segment, index)
      return fail!("segment #{index} is not an object") unless segment.is_a?(Hash)

      sources = Array(segment["source_ids"])
      unknown = sources - @allowed_source_ids
      fail!("segment #{index} cites #{unknown.join(', ')}, which is not approved for this answer") if unknown.any?
      fail!("segment #{index} has no source") if sources.empty? && !segment["unsettled"]
      check_text(segment["text"], "segment #{index}")
    end

    def check_text(text, label)
      return fail!("#{label} has no text") unless text.is_a?(String) && text.strip.present?
      return fail!("#{label} is too long") if text.length > MAX_SEGMENT_LENGTH

      fail!("#{label} contains a link or markup") if text.match?(%r{https?://|www\.|\]\(|<[a-z/!]|`}i)
      text.scan(Assistant::Zakat::AmountBook::PLACEHOLDER).flatten.each do |id|
        fail!("#{label} uses #{id}, which was not issued") unless @book.known?(id)
      end

      bare = text.gsub(Assistant::Zakat::AmountBook::PLACEHOLDER, " ").tr(ARABIC_DIGITS, "01234567890123456789")
      stray = bare.scan(/\d+(?:[.,]\d+)*/) - ALLOWED_NUMBERS
      fail!("#{label} writes figures (#{stray.uniq.join(', ')}) instead of their ids") if stray.any?
    end

    def fail!(message)
      @errors << message
      false
    end
end
