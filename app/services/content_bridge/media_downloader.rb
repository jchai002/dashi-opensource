# Downloads media (images and videos) from URLs extracted by the Chrome
# extension and attaches them to a ContentBridgeItem via ActiveStorage.
# Skips failed downloads gracefully — a missing image shouldn't block the
# entire parse pipeline.
#
# Images are fetched via Net::HTTP. Page URLs (Xiaohongshu/Douyin posts)
# are downloaded via yt-dlp which extracts the actual video CDN URL.
# Falls back to direct HTTP if yt-dlp isn't installed.
module ContentBridge
  class MediaDownloader
    YTDLP_DOMAINS = %w[xiaohongshu.com xhslink.com douyin.com].freeze
    VIDEO_EXTENSIONS = %w[.mp4 .mov .webm .avi .mkv].freeze

    # Downloads media from the given URLs and attaches them to the item.
    #
    # @param urls [Array<String>] image/video URLs to download
    # @param item [CrossPost] record to attach media to
    # @return [Array<String>] filenames of successfully downloaded media
    def download(urls, item)
      downloaded = []

      Array(urls).each do |url|
        next if url.blank?

        if ytdlp_url?(url)
          filename = download_with_ytdlp(url, item)
          downloaded << filename if filename
        else
          filename = filename_from_url(url)
          io = fetch(url)
          next unless io

          item.media.attach(io: io, filename: filename, content_type: content_type_for(filename))
          downloaded << filename
        end
      rescue => e
        Rails.logger.warn("[ContentBridge::MediaDownloader] Failed to download #{url}: #{e.message}")
      end

      downloaded
    end

    private

    # Detect if this URL is a page that yt-dlp should handle (not a direct media file)
    def ytdlp_url?(url)
      uri = URI(url)
      host = uri.host.to_s
      path_ext = File.extname(uri.path).downcase

      # If the URL points to a direct media file, use HTTP instead
      return false if VIDEO_EXTENSIONS.include?(path_ext)

      YTDLP_DOMAINS.any? { |domain| host.end_with?(domain) }
    rescue URI::InvalidURIError
      false
    end

    # Use yt-dlp to download video from a page URL. yt-dlp resolves the
    # actual video CDN URL from the page, handles DRM/auth, and saves
    # the best quality version.
    #
    # Returns the filename on success, nil on failure.
    def download_with_ytdlp(url, item)
      unless ytdlp_available?
        Rails.logger.warn("[ContentBridge::MediaDownloader] yt-dlp not installed, skipping #{url}")
        return nil
      end

      Dir.mktmpdir("dashi_media") do |tmpdir|
        output_template = File.join(tmpdir, "%(id)s.%(ext)s")

        # --no-playlist: single video only
        # -f best: best single-file format (no muxing needed)
        # --no-check-certificates: some CDNs have cert issues from servers
        # --user-agent: mimic a real browser to avoid anti-hotlink blocks
        cmd = [
          ytdlp_path,
          "--no-playlist",
          "-f", "best",
          "--no-warnings",
          "--no-check-certificates",
          "--user-agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
          "-o", output_template,
          url
        ]

        Rails.logger.info("[ContentBridge::MediaDownloader] Running: #{cmd.join(' ')}")

        stdout, stderr, status = Open3.capture3(*cmd)

        unless status.success?
          Rails.logger.warn("[ContentBridge::MediaDownloader] yt-dlp failed for #{url}: #{stderr}")
          return nil
        end

        # Find the downloaded file
        files = Dir.glob(File.join(tmpdir, "*"))
        if files.empty?
          Rails.logger.warn("[ContentBridge::MediaDownloader] yt-dlp produced no output for #{url}")
          return nil
        end

        file_path = files.first
        filename = File.basename(file_path)
        content_type = content_type_for(filename)

        item.media.attach(
          io: File.open(file_path, "rb"),
          filename: filename,
          content_type: content_type
        )

        Rails.logger.info("[ContentBridge::MediaDownloader] yt-dlp downloaded: #{filename}")
        filename
      end
    end

    def ytdlp_available?
      return @ytdlp_available if defined?(@ytdlp_available)

      @ytdlp_available = ytdlp_path.present?
    end

    # Find yt-dlp binary — check PATH and common install locations
    def ytdlp_path
      return @ytdlp_path if defined?(@ytdlp_path)

      @ytdlp_path = [
        `which yt-dlp 2>/dev/null`.strip.presence,
        File.expand_path("~/.local/bin/yt-dlp"),
        "/usr/local/bin/yt-dlp",
        "/usr/bin/yt-dlp"
      ].find { |p| p && File.executable?(p.to_s) }
    end

    BROWSER_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    def fetch(url)
      uri = URI(url)
      response = http_get(uri)

      # Follow one redirect
      if response.is_a?(Net::HTTPRedirection) && response["location"]
        uri = URI(response["location"])
        response = http_get(uri)
      end

      unless response.is_a?(Net::HTTPSuccess)
        Rails.logger.warn("[ContentBridge::MediaDownloader] HTTP #{response.code} for #{url}")
        return nil
      end

      StringIO.new(response.body)
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED => e
      Rails.logger.warn("[ContentBridge::MediaDownloader] Network error for #{url}: #{e.message}")
      nil
    end

    def http_get(uri)
      req = Net::HTTP::Get.new(uri)
      req["User-Agent"] = BROWSER_UA
      Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https",
                      open_timeout: 15, read_timeout: 30) { |http| http.request(req) }
    end

    def filename_from_url(url)
      path = URI(url).path
      name = File.basename(path)
      # Fallback if URL path doesn't have a usable filename
      name.present? && name != "/" ? name : "media_#{SecureRandom.hex(4)}"
    end

    def content_type_for(filename)
      ext = File.extname(filename).downcase
      case ext
      when ".jpg", ".jpeg" then "image/jpeg"
      when ".png" then "image/png"
      when ".gif" then "image/gif"
      when ".webp" then "image/webp"
      when ".mp4" then "video/mp4"
      when ".mov" then "video/quicktime"
      when ".webm" then "video/webm"
      else "application/octet-stream"
      end
    end
  end
end
