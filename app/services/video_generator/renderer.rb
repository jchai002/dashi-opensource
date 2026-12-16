# Renders videos via Remotion Lambda using the official Node.js SDK.
# Shells out to render_lambda.mjs which handles the Lambda invocation,
# progress polling, and returns the S3 output URL.
#
# Photos are uploaded to the Remotion S3 bucket as public URLs.
# Music uses its ActiveStorage URL directly.
require "open3"
require "tempfile"

module VideoGenerator
  class Renderer
    RENDERER_PATH = Rails.root.join("video_renderer").freeze
    RENDER_TIMEOUT = 300 # seconds
    RENDERABLE_IMAGE_EXTENSIONS = {
      "image/jpeg" => ".jpg",
      "image/png" => ".png",
      "image/webp" => ".webp",
      "image/gif" => ".gif"
    }.freeze

    # Renders a video and attaches the MP4 to generated_post.video.
    # @return [Boolean] true if render succeeded
    def render(generated_post)
      spec = generated_post.content_spec
      return false if spec.blank? || !spec.key?("slides")

      start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      success = render_via_lambda(generated_post, spec)
      elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).to_i
      generated_post.update!(render_duration_ms: elapsed_ms)
      success
    end

    private

    def render_via_lambda(generated_post, spec)
      client = LambdaClient.new
      job_id = "render_#{generated_post.id}_#{SecureRandom.hex(4)}"

      # Upload photos to Remotion S3 bucket as URLs
      photos = load_photos(generated_post)
      photo_urls = photos.map.with_index do |photo, i|
        upload = renderable_photo_upload(photo)
        key = "#{job_id}/photo_#{i}#{upload.fetch(:extension)}"
        client.upload_to_s3(key: key, body: upload.fetch(:body), content_type: upload.fetch(:content_type))
      ensure
        upload&.dig(:tempfile)&.close!
      end

      # Upload music to Remotion S3 bucket (same region as Lambda = fast)
      music = upload_music(generated_post, client, job_id)
      width, height = resolution_for(generated_post.aspect_ratio)

      # Build props and write to temp file
      props = {
        spec: spec.merge("photos" => photo_urls, "music" => music),
        width: width,
        height: height
      }

      Dir.mktmpdir("dashi_render") do |tmpdir|
        props_path = File.join(tmpdir, "props.json")
        File.write(props_path, props.to_json)

        result = invoke_lambda_script("render", props_path)

        if result && result["success"] && result["outputFile"]
          video_data = URI.open(result["outputFile"]).read
          generated_post.video.attach(
            io: StringIO.new(video_data),
            filename: "video_#{generated_post.id}.mp4",
            content_type: "video/mp4"
          )
          Rails.logger.info("[VideoGenerator::Renderer] Lambda render complete: #{result['renderId']}")
          true
        else
          Rails.logger.error("[VideoGenerator::Renderer] Lambda render failed: #{result&.dig('error') || 'unknown'}")
          false
        end
      end
    rescue => e
      Rails.logger.error("[VideoGenerator::Renderer] Error: #{e.class} — #{e.message}")
      false
    end

    # Shells out to the Node.js bridge script that uses the official Remotion Lambda SDK.
    def invoke_lambda_script(action, props_path)
      cmd = ["node", "render_lambda.mjs", action, props_path]
      Rails.logger.info("[VideoGenerator::Renderer] Invoking: #{cmd.join(' ')}")

      output, status = Open3.capture2e(*cmd, chdir: RENDERER_PATH.to_s)

      # The script outputs JSON on the last line of stdout
      json_line = output.lines.last&.strip
      Rails.logger.info("[VideoGenerator::Renderer] Exit: #{status.exitstatus}, Output: #{output.last(2000)}")

      JSON.parse(json_line) if json_line&.start_with?("{")
    rescue JSON::ParserError, Errno::ENOENT => e
      Rails.logger.error("[VideoGenerator::Renderer] Script error: #{e.message}")
      nil
    end

    def load_photos(post)
      if post.media_items.any?
        post.media_items.order(:position).filter_map { |mi| mi.file if mi.file.attached? }
      else
        post.photos.to_a
      end
    end

    def renderable_photo_upload(photo)
      content_type = photo.blob.content_type
      if RENDERABLE_IMAGE_EXTENSIONS.key?(content_type)
        return {
          body: photo.download,
          content_type: content_type,
          extension: RENDERABLE_IMAGE_EXTENSIONS.fetch(content_type)
        }
      end

      converted = convert_to_jpeg(photo)
      {
        body: File.binread(converted.path),
        content_type: "image/jpeg",
        extension: ".jpg",
        tempfile: converted
      }
    rescue LoadError, StandardError => e
      Rails.logger.warn("[VideoGenerator::Renderer] Failed to convert #{photo.filename} for Remotion: #{e.class} — #{e.message}")
      {
        body: photo.download,
        content_type: content_type.presence || "application/octet-stream",
        extension: photo.filename.extension_with_delimiter.presence || ".jpg"
      }
    end

    def convert_to_jpeg(photo)
      require "image_processing/vips"

      source = Tempfile.new([ "dashi_render_source", photo.filename.extension_with_delimiter.presence || ".img" ])
      source.binmode
      source.write(photo.download)
      source.flush

      ImageProcessing::Vips
        .source(source.path)
        .convert("jpg")
        .saver(quality: 90)
        .call
    ensure
      source&.close!
    end

    def upload_music(generated_post, client, job_id)
      track = generated_post.music_track
      return nil unless track&.file&.attached?

      ext = track.file.filename.extension_with_delimiter.presence || ".mp3"
      key = "#{job_id}/music#{ext}"
      client.upload_to_s3(
        key: key,
        body: track.file.download,
        content_type: track.file.blob.content_type || "audio/mpeg"
      )
    end

    def resolution_for(aspect_ratio)
      case aspect_ratio
      when "1:1" then [1080, 1080]
      else [1080, 1920]
      end
    end
  end
end
