# Extracts user-submitted content from text input, URLs, and uploaded documents.
#
# Called by BusinessAssistantController to build the full message content before
# passing it to the AI. Handles three content sources:
#   1. Plain text typed by the user
#   2. URLs found in the text — crawled via WebsiteCrawler
#   3. Uploaded files (PDF, DOCX, etc.) — extracted via DocumentExtractor
#
# Returns a single combined string with all parts joined, or nil if blank.
class DocumentContentExtractor
  # URL pattern: matches http(s) links, www. prefixed domains, and bare
  # domains with common TLDs. Intentionally broad to catch informal pastes.
  URL_PATTERN = %r{(?:https?://\S+|(?:www\.)\S+\.\S+|\b\S+\.(?:com|org|net|io|ai|co|app|dev|store|shop|biz|info|me)(?:/\S*)?)}i

  # Build message content from user-typed text and optional uploaded files.
  #
  # @param text [String, nil] raw text from the user input field
  # @param files [Array<ActionDispatch::Http::UploadedFile>, nil] uploaded documents
  # @return [String, nil] combined content string, or nil if nothing usable
  def self.extract(text:, files: nil)
    new(text: text, files: files).extract
  end

  def initialize(text:, files: nil)
    @text = text.to_s.strip
    @files = Array(files).compact_blank
  end

  def extract
    parts = []

    # Extract and crawl any URLs embedded in the text
    urls = extract_urls
    urls.each do |url|
      crawled = WebsiteCrawler.new.crawl(url)
      if crawled.present?
        parts << "Here's content from my website:\n\n#{crawled}"
      else
        parts << "[Shared a link to #{url} but content could not be fetched]"
      end
    end

    # Include the raw typed text (URLs stay in the text so the AI sees them)
    parts.unshift(@text) if @text.present?

    # Process each uploaded file through the document extractor
    @files.each do |file|
      doc_text = DocumentExtractor.call(file)
      if doc_text.present?
        parts << "Here's my uploaded document:\n\n#{doc_text}"
      else
        parts << "[Uploaded #{file.original_filename} but no text could be extracted]"
      end
    end

    parts.join("\n\n").presence
  end

  private

  # Scan the typed text for URLs, strip trailing punctuation, and deduplicate.
  def extract_urls
    @text.scan(URL_PATTERN)
         .map(&:strip)
         .map { |u| u.sub(/[.,;:!?)]+\z/, "") }
         .uniq
  end
end
