# Shared view helpers for Dashi layouts, billing labels, localization,
# markdown rendering, and platform display components.
module ApplicationHelper
  RTL_LOCALES = %i[ar ur he].freeze

  # Whether the current locale reads right-to-left (Arabic, Urdu, Hebrew).
  # Used by layouts to set dir="rtl" on the <html> tag so DaisyUI and
  # Tailwind logical properties flip automatically.
  def rtl?
    RTL_LOCALES.include?(I18n.locale)
  end

  # Returns "rtl" or "ltr" for the HTML dir attribute.
  def html_dir
    rtl? ? "rtl" : "ltr"
  end

  # Displays the universal infinity symbol for unlimited usage caps.
  def billing_limit_label(limit)
    limit.nil? ? "∞" : limit
  end

  # Looks up owner-facing billing copy with an English fallback. Some secondary
  # locale files intentionally carry English billing copy, and this keeps billing
  # gates readable even if a locale has not translated a newer upsell key yet.
  def billing_text(key, default_key: nil, **options)
    fallback_options = options.merge(locale: :en)
    fallbacks = []
    fallbacks << :"billing.#{default_key}" if default_key
    english_specific = I18n.t("billing.#{key}", **fallback_options, default: nil)
    fallbacks << english_specific if english_specific.present?
    fallbacks << I18n.t("billing.#{default_key}", **fallback_options) if default_key

    t("billing.#{key}", **options, default: fallbacks)
  end

  # Map of locale codes to their native display names for the language selector.
  LOCALE_NAMES = {
    en: "English", "zh-CN": "简体中文", "zh-TW": "繁體中文", vi: "Tiếng Việt",
    ko: "한국어", es: "Español", ja: "日本語", ar: "العربية",
    hi: "हिन्दी", gu: "ગુજરાતી", pa: "ਪੰਜਾਬੀ", pt: "Português",
    fr: "Français", ru: "Русский", fa: "فارسی", ur: "اردو",
    th: "ไทย", tl: "Filipino", sr: "Srpski"
  }.freeze

  # Render markdown text as sanitized HTML. Used for knowledge base previews
  # and anywhere else we display AI-generated markdown content.
  def render_markdown(text)
    return "" if text.blank?

    # Strip triple-backtick fences the AI sometimes wraps output in
    text = text.gsub(/\A\s*```\w*\n?/, "").gsub(/\n?```\s*\z/, "")

    renderer = Redcarpet::Render::HTML.new(hard_wrap: true, no_styles: true)
    markdown = Redcarpet::Markdown.new(renderer, autolink: true, tables: true, fenced_code_blocks: true)
    sanitize(markdown.render(text), tags: %w[h1 h2 h3 h4 p br strong em ul ol li a code pre table thead tbody tr th td hr], attributes: %w[href])
  end

  # Maps a platform name to brand-colored badge classes for consistent
  # display across conversations, cross posts, and generated posts.
  def platform_badge_class(platform)
    case platform.to_s
    when "facebook" then "bg-blue-600 text-white opacity-70"
    when "instagram" then "bg-fuchsia-600 text-white opacity-70"
    when "tiktok" then "bg-teal-600 text-white opacity-70"
    when "xiaohongshu" then "bg-red-600 text-white opacity-70"
    when "google" then "bg-amber-500 text-white opacity-70"
    else "badge-neutral"
    end
  end

  # Maps a content type (video/photo) to a badge color class. Yellow for
  # video/slideshow content, neutral gray for photo/image content.
  def content_type_badge_class(content_type)
    case content_type.to_s
    when "slideshow", "video" then "badge-warning"
    when "photo_post", "image" then "badge-neutral"
    else "badge-ghost"
    end
  end

  # Maps a conversation type (dm, comment, review) to a badge color class.
  # Used on message/comment/review cards for visual differentiation.
  def conversation_type_badge_class(type)
    case type.to_s
    when "dm", "direct_message" then "bg-cyan-600 text-white opacity-70"
    when "comment" then "bg-violet-600 text-white opacity-70"
    when "review" then "bg-amber-600 text-white opacity-70"
    else "badge-neutral"
    end
  end

  # Maps a record status to a DaisyUI badge color class. Used across
  # video contents, cross posts, and message cards.
  def status_badge_class(status)
    case status.to_s
    when "ready", "sent", "posted", "parsed" then "badge-success"
    when "failed", "draft_failed", "send_failed" then "badge-error"
    when "no_response" then "badge-ghost"
    when "analyzing", "planning", "rendering", "adapting", "parsing", "unprocessed", "pending_draft", "revising", "publishing", "approved" then "badge-info"
    when "pending_approval" then "badge-warning"
    else "badge-outline"
    end
  end

  # Parse a user message that may contain extracted document/website text.
  # Returns { text: "typed text" or nil, document_count: N, url_count: N }.
  # The full extracted text stays in the DB for the AI — we just don't show it.
  def assistant_message_parts(content)
    AssistantMessageDisplay.parts(content)
  end

  # Absolute URL for an ActiveStorage attachment, required by the Chrome
  # extension which can't resolve relative paths. Uses the proxy endpoint
  # (streams through Rails) instead of redirecting to the object storage host, so
  # the extension doesn't need provider-specific host_permissions.
  def absolute_blob_url(attachment)
    host = ENV.fetch("APP_HOST") { "http://localhost:3000" }
    rails_storage_proxy_url(attachment, host: host)
  end

  # Media URLs for the generated post extension flow. Returns video URL for
  # slideshows, output_images URLs for photo posts, or empty array.
  def generated_post_media_urls(item)
    if item.video.attached?
      [absolute_blob_url(item.video)]
    elsif item.output_images.attached?
      item.output_images.map { |img| absolute_blob_url(img) }
    else
      []
    end
  end

  # Media URLs for cross-post extension flow. Prefers ActiveStorage blobs,
  # falls back to original CDN URLs from parsed_content for older records
  # where media was never downloaded.
  def cross_post_media_urls(item)
    if item.media.attached?
      item.media.map { |m| absolute_blob_url(m) }
    else
      Array(item.parsed_content&.dig("media_urls"))
    end
  end
end
