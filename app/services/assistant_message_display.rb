# Parses assistant chat content into UI-safe display text and attachment counts.
class AssistantMessageDisplay
  WEBSITE_MARKER = "Here's content from my website:"
  WEBSITE_FALLBACK_MARKER = "[Shared a link to "
  DOCUMENT_MARKER = "Here's my uploaded document:"
  DOCUMENT_FALLBACK_MARKER = "[Uploaded "

  def self.parts(content)
    new(content).parts
  end

  def initialize(content)
    @content = content.to_s
  end

  def parts
    return { text: content, document_count: 0, url_count: 0 } if content.blank?

    document_count = content.scan(DOCUMENT_MARKER).length + content.scan(DOCUMENT_FALLBACK_MARKER).length
    url_count = content.scan(WEBSITE_MARKER).length + content.scan(WEBSITE_FALLBACK_MARKER).length

    if document_count.zero? && url_count.zero?
      return { text: content, document_count: 0, url_count: 0 }
    end

    {
      text: typed_text.presence,
      document_count: document_count,
      url_count: url_count
    }
  end

  private

  attr_reader :content

  def typed_text
    marker_index = [
      content.index(WEBSITE_MARKER),
      content.index(WEBSITE_FALLBACK_MARKER),
      content.index(DOCUMENT_MARKER),
      content.index(DOCUMENT_FALLBACK_MARKER)
    ].compact.min

    marker_index ? content[0...marker_index].strip : content.strip
  end
end
