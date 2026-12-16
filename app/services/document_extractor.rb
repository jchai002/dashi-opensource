# Extracts plain text from uploaded files (PDF, DOCX, XLSX, CSV, TXT, MD, images).
# Used by BusinessAssistantController to inject document content into the AI chat.
# Returns the extracted text as a string, or nil if extraction fails.
#
# Strategy by file type:
#   - Images (JPG, PNG, WebP): sent directly to Gemini Flash vision for OCR
#   - PDFs: try text extraction first; if too little text, fall back to vision
#   - Other docs (DOCX, XLSX, CSV, TXT, MD): text extraction only
class DocumentExtractor
  # Allowed MIME types — validated alongside file extension to prevent
  # malicious files with spoofed extensions from being processed.
  ALLOWED_CONTENT_TYPES = %w[
    application/pdf
    application/vnd.openxmlformats-officedocument.wordprocessingml.document
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
    application/vnd.ms-excel
    text/csv
    text/plain
    text/markdown
    image/jpeg
    image/png
    image/webp
  ].freeze

  IMAGE_EXTENSIONS = %w[.jpg .jpeg .png .webp].freeze

  # Minimum text length to consider a PDF as having real text content.
  # Below this threshold, we assume it's a scanned/image PDF and use vision.
  PDF_TEXT_THRESHOLD = 20

  VISION_PROMPT = "Extract ALL text from this image. Include every item, price, " \
    "description, heading, and detail you can see. Output the text exactly as it " \
    "appears, organized logically. If it's a menu, preserve the structure with " \
    "categories, items, and prices."

  def self.call(uploaded_file)
    new(uploaded_file).extract
  end

  def initialize(uploaded_file)
    @file = uploaded_file
    @ext = File.extname(uploaded_file.original_filename).downcase
    @content_type = uploaded_file.content_type
  end

  def extract
    unless ALLOWED_CONTENT_TYPES.include?(@content_type)
      Rails.logger.warn "[DocumentExtractor] Rejected content type: #{@content_type} (filename: #{@file.original_filename})"
      return nil
    end

    case @ext
    when *IMAGE_EXTENSIONS then extract_image_vision
    when ".pdf"            then extract_pdf_with_fallback
    when ".docx"           then extract_docx
    when ".xlsx", ".xls"   then extract_spreadsheet
    when ".csv"            then extract_csv
    when ".txt", ".md"     then extract_plaintext
    else
      Rails.logger.warn "[DocumentExtractor] Unsupported file type: #{@ext}"
      nil
    end
  rescue => e
    Rails.logger.warn "[DocumentExtractor] Extraction failed (#{@ext}): #{e.message}"
    nil
  end

  private

  # ── Image files → direct vision OCR ──────────────────────────────────

  def extract_image_vision
    @file.tempfile.rewind
    image_data = Base64.strict_encode64(@file.tempfile.read)

    result = vision_extract([ { data: image_data, mime_type: @content_type } ])
    Rails.logger.info "[DocumentExtractor] Vision extracted #{result&.length || 0} chars from image"
    result
  end

  # ── PDF → text first, vision fallback ────────────────────────────────

  def extract_pdf_with_fallback
    text = extract_pdf
    if text.present? && text.length >= PDF_TEXT_THRESHOLD
      Rails.logger.info "[DocumentExtractor] PDF text extraction: #{text.length} chars"
      return text
    end

    Rails.logger.info "[DocumentExtractor] PDF text too short (#{text&.length || 0} chars), falling back to vision"
    extract_pdf_vision
  end

  def extract_pdf
    reader = PDF::Reader.new(@file.tempfile)
    reader.pages.map(&:text).join("\n\n").strip.presence
  end

  # Send the raw PDF to Gemini — it handles multi-page PDFs natively.
  def extract_pdf_vision
    @file.tempfile.rewind
    pdf_data = Base64.strict_encode64(@file.tempfile.read)

    result = vision_extract([ { data: pdf_data, mime_type: "application/pdf" } ])
    Rails.logger.info "[DocumentExtractor] Vision extracted #{result&.length || 0} chars from PDF"
    result
  end

  # ── Text-based extractors (unchanged) ────────────────────────────────

  def extract_docx
    doc = Docx::Document.open(@file.tempfile.path)
    doc.paragraphs.map(&:text).reject(&:blank?).join("\n").strip.presence
  end

  def extract_spreadsheet
    spreadsheet = Roo::Spreadsheet.open(@file.tempfile.path, extension: @ext)
    sheets = spreadsheet.sheets.map do |sheet_name|
      spreadsheet.default_sheet = sheet_name
      rows = spreadsheet.parse.map { |row| row.join("\t") }
      "#{sheet_name}:\n#{rows.join("\n")}"
    end
    sheets.join("\n\n").strip.presence
  end

  def extract_csv
    @file.tempfile.rewind
    @file.tempfile.read.force_encoding("UTF-8").strip.presence
  end

  def extract_plaintext
    @file.tempfile.rewind
    @file.tempfile.read.force_encoding("UTF-8").strip.presence
  end

  # ── Vision helper ────────────────────────────────────────────────────

  # Calls Gemini Flash vision to extract text from images or PDFs.
  # Uses the lite model for cost efficiency — OCR doesn't need heavy reasoning.
  def vision_extract(images)
    provider = AI::ProviderFactory.fast_provider
    response = provider.draft(
      prompt: VISION_PROMPT,
      system: "You are an OCR assistant. Extract text from images accurately.",
      images: images
    )
    response.text.strip.presence
  rescue => e
    Rails.logger.warn "[DocumentExtractor] Vision extraction failed: #{e.message}"
    nil
  end
end
