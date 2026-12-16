require "resolv"
require "ipaddr"

# Crawls a business website to extract text content for the onboarding KB.
#
# Given a URL, fetches the homepage, extracts readable text with Nokogiri,
# then asks the AI which internal links are worth following (about, menu,
# contact, etc.). Fetches those pages too and returns combined text.
#
# Used by OnboardingController when a user pastes a URL in the chat.
# The returned text is injected into the conversation like a document upload,
# and the existing KB extraction pipeline handles the rest.
class WebsiteCrawler
  MAX_FOLLOW_LINKS = 5
  MAX_TOTAL_CHARS  = 8_000
  FETCH_TIMEOUT    = 10 # seconds
  MAX_REDIRECTS    = 3

  LINK_SELECTION_PROMPT = <<~PROMPT.freeze
    You are analyzing a business website to help build a knowledge base.

    Below is text extracted from the homepage, followed by a list of internal links found on the page.

    From the link list, pick up to 5 links most likely to help us learn about this business.
    Good examples:
    - About / Our Story — who they are, what they do
    - Menu / Services / Products — what they offer
    - Pricing / Rates — how much things cost
    - Hours / Location / Contact — how to reach or visit them
    - FAQ / Reviews / Testimonials — what customers ask or say
    - Team / Staff — who works there

    Skip generic links like blog posts, privacy policy, terms of service, login, or social media.

    Respond with ONLY a JSON array of the selected URLs, nothing else. Example:
    ["https://example.com/about", "https://example.com/menu"]

    If none of the links look useful, respond with an empty array: []
  PROMPT

  def initialize(provider: Brain.default_provider)
    @provider = provider
  end

  # Main entry point. Returns extracted text from the website, or nil on failure.
  def crawl(url)
    url = normalize_url(url)
    uri = URI(url)

    # Fetch and parse homepage
    homepage_html = fetch(uri)
    return nil unless homepage_html

    doc = Nokogiri::HTML(homepage_html)
    homepage_text = extract_text(doc)
    return nil if homepage_text.blank?

    # Collect internal links from the homepage
    internal_links = extract_internal_links(doc, uri)

    # Ask AI which links to follow
    follow_urls = select_links_with_ai(homepage_text, internal_links)

    # Fetch follow-up pages
    pages = [{ url: url, text: homepage_text }]
    follow_urls.each do |link_url|
      break if pages.sum { |p| p[:text].length } >= MAX_TOTAL_CHARS

      page_html = fetch(URI(link_url))
      next unless page_html

      page_text = extract_text(Nokogiri::HTML(page_html))
      next if page_text.blank?

      pages << { url: link_url, text: page_text }
    end

    # Combine all page text with headers
    combined = pages.map { |p| "--- #{p[:url]} ---\n#{p[:text]}" }.join("\n\n")
    combined.truncate(MAX_TOTAL_CHARS)
  rescue URI::InvalidURIError, SocketError, Errno::ECONNREFUSED, Net::OpenTimeout, Net::ReadTimeout => e
    Rails.logger.warn "[WebsiteCrawler] Failed to crawl #{url}: #{e.message}"
    nil
  end

  private

  def normalize_url(url)
    url = url.strip
    url = "https://#{url}" unless url.match?(%r{\Ahttps?://}i)
    url
  end

  # Returns true if the resolved IP is private, loopback, or link-local.
  # Prevents SSRF attacks targeting internal services or cloud metadata endpoints.
  def private_ip?(host)
    resolved = Resolv.getaddress(host)
    addr = IPAddr.new(resolved)
    addr.private? || addr.loopback? || addr.link_local?
  rescue Resolv::ResolvError, IPAddr::InvalidAddressError
    true # If we can't resolve, err on the side of caution
  end

  # Fetch a page with redirect following and timeout.
  def fetch(uri, redirects = 0)
    return nil if redirects > MAX_REDIRECTS
    return nil if private_ip?(uri.host)

    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = (uri.scheme == "https")
    http.open_timeout = FETCH_TIMEOUT
    http.read_timeout = FETCH_TIMEOUT

    request = Net::HTTP::Get.new(uri)
    request["User-Agent"] = "DashiBot/1.0 (business profile builder)"

    response = http.request(request)

    case response
    when Net::HTTPSuccess
      response.body.force_encoding("UTF-8")
    when Net::HTTPRedirection
      location = response["location"]
      redirect_uri = location.start_with?("http") ? URI(location) : URI.join(uri, location)
      fetch(redirect_uri, redirects + 1)
    else
      Rails.logger.warn "[WebsiteCrawler] HTTP #{response.code} for #{uri}"
      nil
    end
  rescue OpenSSL::SSL::SSLError => e
    Rails.logger.warn "[WebsiteCrawler] SSL error for #{uri}: #{e.message}"
    nil
  end

  # Strip scripts, styles, nav, footer, and return clean readable text.
  def extract_text(doc)
    # Remove elements that don't contain useful content
    doc.css("script, style, nav, footer, header, iframe, noscript, svg, form").remove

    # Get text, collapse whitespace, strip blank lines
    text = doc.css("body").text
    text = text.gsub(/[ \t]+/, " ")           # collapse horizontal whitespace
    text = text.gsub(/\n{3,}/, "\n\n")        # collapse excessive newlines
    text.strip.presence
  end

  # Extract all internal links (same domain) from the page.
  def extract_internal_links(doc, base_uri)
    links = []
    doc.css("a[href]").each do |a|
      href = a["href"].to_s.strip
      next if href.empty? || href.start_with?("#", "mailto:", "tel:", "javascript:")

      begin
        link_uri = href.start_with?("http") ? URI(href) : URI.join(base_uri, href)
        # Same domain only
        next unless link_uri.host == base_uri.host
        # Skip anchors and files
        next if link_uri.path.match?(/\.(pdf|jpg|png|gif|svg|css|js|zip|mp4|mp3)$/i)

        full_url = "#{link_uri.scheme}://#{link_uri.host}#{link_uri.path}"
        links << full_url unless links.include?(full_url)
      rescue URI::InvalidURIError
        next
      end
    end

    links.first(20) # Cap to avoid sending too many to the AI
  end

  # Ask the AI to pick the most useful links to follow.
  def select_links_with_ai(homepage_text, links)
    return [] if links.empty?

    # Truncate homepage text for the AI call to keep it fast
    preview = homepage_text.truncate(3000)
    prompt = "Homepage text:\n#{preview}\n\nInternal links found:\n#{links.join("\n")}\n\n#{LINK_SELECTION_PROMPT}"

    response = @provider.draft(
      prompt: prompt,
      system: "You are a helpful assistant that selects relevant links from a website.",
      max_tokens: nil
    )

    # Parse the JSON array from the AI response
    json_text = response.text.strip
    # Handle markdown-fenced JSON
    json_text = json_text.gsub(/\A```\w*\n?/, "").gsub(/\n?```\s*\z/, "")
    urls = JSON.parse(json_text)
    urls.is_a?(Array) ? urls.first(MAX_FOLLOW_LINKS) : []
  rescue JSON::ParserError => e
    Rails.logger.warn "[WebsiteCrawler] AI returned invalid JSON for link selection: #{e.message}"
    []
  end
end
