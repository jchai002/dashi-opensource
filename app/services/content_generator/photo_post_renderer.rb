# Renders photo posts via Remotion Lambda using the Node.js bridge script.
# Each slide in content_spec is rendered as a static JPEG using the PhotoStill
# composition — same text overlay styles as video posts.
require "open3"

module ContentGenerator
  class PhotoPostRenderer
    RENDERER_PATH = Rails.root.join("video_renderer").freeze

    # Renders each slide as a still image and attaches output JPEGs.
    # @return [Boolean] true if rendering succeeded
    def render(generated_post)
      spec = generated_post.content_spec
      return false if spec.blank? || !spec.key?("slides")

      photos = load_photos(generated_post)
      return false if photos.empty?

      render_via_lambda(generated_post, spec, photos)
    rescue => e
      Telemetry::Tracing.degraded("render.raw_photo_fallback", attributes: { "error.type" => e.class.name })
      Rails.logger.error("[PhotoPostRenderer] Lambda failed: #{e.message}, falling back to raw photos")
      render_without_remotion(generated_post, photos)
    end

    private

    def render_via_lambda(generated_post, spec, photos)
      client = VideoGenerator::LambdaClient.new
      job_id = "photo_#{generated_post.id}_#{SecureRandom.hex(4)}"

      # Upload photos to Remotion S3 bucket
      photo_urls = photos.map.with_index do |photo, i|
        ext = photo.filename.extension_with_delimiter.presence || ".jpg"
        key = "#{job_id}/photo_#{i}#{ext}"
        client.upload_to_s3(key: key, body: photo.download, content_type: photo.blob.content_type)
      end

      slides = spec["slides"]
      width, height = resolution_for(generated_post.aspect_ratio)
      rendered_images = []

      Dir.mktmpdir("dashi_photo_render") do |tmpdir|
        slides.each_with_index do |slide, i|
          photo_idx = (slide["photo_index"] || i).clamp(0, photo_urls.length - 1)
          overlay = normalize_overlay(slide["text_overlay"])

          props = {
            photo: photo_urls[photo_idx],
            textOverlay: overlay,
            width: width,
            height: height
          }

          props_path = File.join(tmpdir, "still_#{i}.json")
          File.write(props_path, props.to_json)

          result = invoke_lambda_script("still", props_path)

          if result && result["success"] && result["outputFile"]
            image_data = URI.open(result["outputFile"]).read
            rendered_images << {
              io: StringIO.new(image_data),
              filename: "post_#{generated_post.id}_#{i + 1}.jpg",
              content_type: "image/jpeg"
            }
          else
            Telemetry::Tracing.degraded("render.slide_fallback", attributes: { "dashi.slide.index" => i })
            Rails.logger.warn("[PhotoPostRenderer] Failed to render still #{i}: #{result&.dig('error')}")
            rendered_images << raw_image_attachment(generated_post, photos[photo_idx], i)
          end
        end
      end

      if rendered_images.any?
        replace_output_images(generated_post, rendered_images)
        true
      else
        Telemetry::Tracing.degraded("render.raw_photo_fallback")
        Rails.logger.warn("[PhotoPostRenderer] No rendered stills produced; falling back to raw photos")
        render_without_remotion(generated_post, photos)
      end
    end

    def invoke_lambda_script(action, props_path)
      cmd = [ "node", "render_lambda.mjs", action, props_path ]
      output, status = Open3.capture2e(*cmd, chdir: RENDERER_PATH.to_s)
      json_line = output.lines.last&.strip
      JSON.parse(json_line) if json_line&.start_with?("{")
    rescue JSON::ParserError, Errno::ENOENT => e
      Rails.logger.error("[PhotoPostRenderer] Script error: #{e.message}")
      nil
    end

    def load_photos(post)
      if post.media_items.any?
        post.media_items.order(:position).filter_map { |mi| mi.file if mi.file.attached? }
      elsif post.photos.attached?
        post.photos.to_a
      else
        []
      end
    end

    def normalize_overlay(overlay)
      return nil if overlay.nil?

      normalized = overlay.is_a?(Array) ? overlay.first : overlay
      return normalized unless normalized.is_a?(Hash)

      text = normalized["text"]
      return normalized unless text.is_a?(Hash)

      normalized = normalized.dup
      normalized["text"] = text["text"].to_s
      normalized["style"] = text["style"] if normalized["style"].blank? && text["style"].present?
      normalized
    end

    def resolution_for(aspect_ratio)
      case aspect_ratio
      when "1:1" then [ 1080, 1080 ]
      else [ 1080, 1920 ]
      end
    end

    def render_without_remotion(generated_post, photos)
      raw_images = photos.map.with_index do |photo, i|
        raw_image_attachment(generated_post, photo, i)
      end
      replace_output_images(generated_post, raw_images)
      true
    end

    def raw_image_attachment(generated_post, photo, index)
      {
        io: StringIO.new(photo.download),
        filename: "post_#{generated_post.id}_#{index + 1}.jpg",
        content_type: photo.blob.content_type.presence || "image/jpeg"
      }
    end

    def replace_output_images(generated_post, attachments)
      generated_post.output_images.purge
      attachments.each { |attachment| generated_post.output_images.attach(**attachment) }
    end
  end
end
