# Content Bridge pipeline step 1: Extracts structured content from raw data
# sent by the Chrome extension. The extension does DOM extraction with known
# selectors, so most data arrives pre-structured (title, body, hashtags, etc.).
#
# AI is only called as a fallback when the note type implies media (video/image)
# but the extension couldn't find it — the AI re-parses raw_html to find
# missing content. This saves cost and latency for the common case.
#
# After parsing, MediaDownloader fetches images/video via HTTP or yt-dlp.
class ParseContentJob < ApplicationJob
  queue_as :default

  def perform(item_id)
    item = CrossPost.find(item_id)
    return unless item.pending?

    item.parsing!

    raw = item.raw_data
    parsed = build_parsed_content(raw)
    ai_response = nil

    # AI fallback: note type says video/image but we have no media URLs
    if needs_ai_fallback?(raw, parsed)
      parser = ContentBridge::Parser.new
      result = parser.parse(raw, source_platform: item.source_platform)
      ai_response = result.ai_response
      AI::UsageLogger.log(business: item.business, caller: "content_bridge.parse", response: ai_response)

      # Merge AI results into parsed content, preferring extension data
      parsed[:title] = result.title if parsed[:title].blank?
      parsed[:body] = result.body if parsed[:body].blank?
      parsed[:hashtags] = result.hashtags if parsed[:hashtags].empty?
      parsed[:author] = result.author if parsed[:author].blank?
      parsed[:media_urls] = (parsed[:media_urls] + result.media_urls).uniq
    end

    # Download media (images via HTTP, videos via yt-dlp)
    downloader = ContentBridge::MediaDownloader.new
    filenames = downloader.download(parsed[:media_urls], item)

    attrs = {
      parsed_content: parsed,
      media_paths: filenames,
      status: :parsed,
      post_type: infer_post_type(parsed)
    }

    # Only record AI metrics if AI was actually called
    if ai_response
      attrs.merge!(
        ai_provider: ai_response.model,
        ai_latency_ms: ai_response.latency_ms,
        ai_input_tokens: ai_response.input_tokens,
        ai_output_tokens: ai_response.output_tokens,
        ai_cost_cents: ai_response.cost_cents
      )
    end

    item.update!(attrs)
    create_initial_adaptations(item, parsed)
  rescue => e
    # Error strategy: re-raise — lets ActiveJob retry. Mark record as failed
    # so the UI reflects the error while retries are in progress.
    item&.failed! if item&.persisted? && !item&.failed?
    raise
  end

  private

  # Build parsed content directly from extension's pre-structured data.
  # No AI needed — the extension already extracted fields via DOM selectors.
  def build_parsed_content(raw)
    {
      title: raw["title"].to_s.strip,
      body: raw["body"].to_s.strip,
      hashtags: Array(raw["hashtags"]).map { |t| t.to_s.delete("#").strip }.reject(&:blank?),
      author: raw["author"].to_s.strip,
      note_type: raw["note_type"].to_s.strip,
      media_urls: collect_media_urls(raw)
    }
  end

  # Collect all media URLs from extension data, filtering out blob: URLs
  # (browser-only, not downloadable) and deduplicating.
  #
  # Images come first and preserve the extension's order (carousel slide order).
  # Thumbnails are only appended for video notes — for image posts they'd
  # duplicate the carousel images with different CDN URLs and scramble the order.
  def collect_media_urls(raw)
    # Video notes: download video via yt-dlp + thumbnails for grid card display
    if raw["note_type"] == "video"
      urls = Array(raw["videos"]).reject { |u| u.start_with?("blob:") }
      urls << raw["source_url"] if raw["source_url"].present?
      urls += Array(raw["thumbnails"]).select { |u| u.start_with?("http") }
      return urls.select(&:present?).uniq
    end

    # Image notes: download images, skip thumbnails (they'd duplicate with different CDN URLs)
    urls = Array(raw["images"]).dup
    urls += Array(raw["videos"]).reject { |u| u.start_with?("blob:") }
    urls.select(&:present?).uniq
  end

  # Auto-create adaptations for all 3 platforms with the original (untranslated)
  # text so the user can post as-is or click "Adapt to English" later.
  # Title is always stored separately in adapted_title for all platforms.
  # The UI handles display: FB shows title as its own field, IG/TikTok
  # merge title + body into one block.
  def create_initial_adaptations(item, parsed)
    %w[facebook instagram tiktok].each do |platform|
      item.content_adaptations.find_or_create_by!(target_platform: platform) do |a|
        a.post_body = parsed[:body]
        a.title = parsed[:title].presence
        a.hashtags = parsed[:hashtags]
        a.status = :ready
      end
    end
  end

  # Map the extension's note_type string to the post_type enum.
  # Falls back to checking media URLs when note_type is ambiguous (e.g. "normal").
  def infer_post_type(parsed)
    case parsed[:note_type]
    when "video" then :video
    when "image" then :image
    else
      # Xiaohongshu sends "normal" or "text" for image posts — check if we have image URLs
      parsed[:media_urls].any? ? :image : :text
    end
  end

  # AI fallback is needed when the note type implies media but we have none.
  # Also triggers if title AND body are both empty (selector failure).
  def needs_ai_fallback?(raw, parsed)
    return true if parsed[:title].blank? && parsed[:body].blank?

    note_type = raw["note_type"].to_s
    has_media = parsed[:media_urls].any?

    case note_type
    when "video"
      # blob: URLs don't count — we need a real downloadable URL or source_url
      !has_media && raw["raw_html"].present?
    when "image"
      !has_media && raw["raw_html"].present?
    else
      false
    end
  end
end
