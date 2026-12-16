# Verifies still rendering, raw-photo fallbacks, and signals for degraded output.
require "rails_helper"

RSpec.describe ContentGenerator::PhotoPostRenderer do
  let(:renderer) { described_class.new }
  let(:business) { create(:business) }

  describe "#render" do
    it "returns false when content_spec is blank" do
      post = create(:generated_post, business: business, content_spec: {})
      expect(renderer.render(post)).to be false
    end

    it "returns false when content_spec has no slides" do
      post = create(:generated_post, business: business, content_spec: { "caption" => "hi" })
      expect(renderer.render(post)).to be false
    end

    it "returns true with a valid spec and media items" do
      post = create(:generated_post, :photo_post, business: business, content_spec: {
        "slides" => [
          { "type" => "single", "photo_index" => 0, "duration_sec" => 3,
            "text_overlay" => { "text" => "Hello", "position" => "bottom_center", "style" => "bold_white" } }
        ],
        "caption" => "Test"
      })
      media_item = create(:media_item, business: business)
      post.post_media_items.create!(media_item: media_item, position: 0)

      result = renderer.render(post)
      expect(result).to be true
    end

    it "returns true even with no rendered outputs (graceful fallback)" do
      post = create(:generated_post, :photo_post, business: business, content_spec: {
        "slides" => [
          { "type" => "single", "photo_index" => 5, "duration_sec" => 3 }
        ],
        "caption" => "Test"
      })
      media_item = create(:media_item, business: business)
      post.post_media_items.create!(media_item: media_item, position: 0)

      result = renderer.render(post)
      expect(result).to be true
    end

    it "works with legacy direct photo attachments" do
      post = create(:generated_post, :photo_post, business: business, content_spec: {
        "slides" => [
          { "type" => "single", "photo_index" => 0, "duration_sec" => 3 }
        ],
        "caption" => "Test"
      })
      post.photos.attach(
        io: StringIO.new("fake-image-data"),
        filename: "test.jpg",
        content_type: "image/jpeg"
      )

      result = renderer.render(post)
      expect(result).to be true
    end

    it "replaces old output images when rendering again" do
      post = create(:generated_post, :photo_post, business: business, content_spec: {
        "slides" => [
          { "type" => "single", "photo_index" => 0, "duration_sec" => 3 },
          { "type" => "single", "photo_index" => 1, "duration_sec" => 3 }
        ],
        "caption" => "Test"
      })
      post.photos.attach(
        io: StringIO.new("photo-one"),
        filename: "one.jpg",
        content_type: "image/jpeg"
      )
      post.photos.attach(
        io: StringIO.new("photo-two"),
        filename: "two.jpg",
        content_type: "image/jpeg"
      )
      post.output_images.attach(
        io: StringIO.new("old-output"),
        filename: "old.jpg",
        content_type: "image/jpeg"
      )

      allow(renderer).to receive(:render_via_lambda).and_raise(RuntimeError, "force fallback")
      expect(Telemetry::Tracing).to receive(:degraded).with("render.raw_photo_fallback", attributes: { "error.type" => "RuntimeError" })

      result = renderer.render(post)

      expect(result).to be true
      post.reload
      expect(post.output_images.count).to eq(2)
      expect(post.output_images.map { |img| img.filename.to_s })
        .to contain_exactly("post_#{post.id}_1.jpg", "post_#{post.id}_2.jpg")
    end

    it "keeps one output image per slide when an individual still fails" do
      post = create(:generated_post, :photo_post, business: business, content_spec: {
        "slides" => [
          { "type" => "single", "photo_index" => 0, "duration_sec" => 3 },
          { "type" => "single", "photo_index" => 1, "duration_sec" => 3 }
        ],
        "caption" => "Test"
      })
      2.times do |index|
        post.photos.attach(
          io: StringIO.new("photo-#{index}"),
          filename: "photo-#{index}.jpg",
          content_type: "image/jpeg"
        )
      end

      lambda_client = instance_double(VideoGenerator::LambdaClient)
      allow(VideoGenerator::LambdaClient).to receive(:new).and_return(lambda_client)
      allow(lambda_client).to receive(:upload_to_s3).and_return("https://example.com/photo-0.jpg", "https://example.com/photo-1.jpg")
      allow(renderer).to receive(:invoke_lambda_script)
        .and_return({ "success" => true, "outputFile" => "https://example.com/rendered-0.jpg" },
          { "success" => false, "error" => "render failed" })
      allow(URI).to receive(:open).with("https://example.com/rendered-0.jpg").and_return(StringIO.new("rendered-photo"))
      expect(Telemetry::Tracing).to receive(:degraded).with("render.slide_fallback", attributes: { "dashi.slide.index" => 1 })

      result = renderer.render(post)

      expect(result).to be true
      post.reload
      expect(post.output_images.count).to eq(2)
      expect(post.output_images.map { |img| img.filename.to_s }).to eq([
        "post_#{post.id}_1.jpg",
        "post_#{post.id}_2.jpg"
      ])
    end
  end

  describe "private helpers" do
    describe "#normalize_overlay" do
      it "returns nil for nil input" do
        expect(renderer.send(:normalize_overlay, nil)).to be_nil
      end

      it "returns the overlay as-is for a hash" do
        overlay = { "text" => "hi" }
        expect(renderer.send(:normalize_overlay, overlay)).to eq(overlay)
      end

      it "extracts first element from an array" do
        overlay = [ { "text" => "hi" }, { "text" => "bye" } ]
        expect(renderer.send(:normalize_overlay, overlay)).to eq({ "text" => "hi" })
      end

      it "coerces nested text hashes into the Remotion text overlay shape" do
        overlay = {
          "text" => { "text" => "Dreamland", "style" => "bar_dark" },
          "position" => "top_left"
        }

        expect(renderer.send(:normalize_overlay, overlay)).to eq({
          "text" => "Dreamland",
          "style" => "bar_dark",
          "position" => "top_left"
        })
      end
    end

    describe "#resolution_for" do
      it "returns 1080x1080 for 1:1" do
        expect(renderer.send(:resolution_for, "1:1")).to eq([ 1080, 1080 ])
      end

      it "returns 1080x1920 for 9:16" do
        expect(renderer.send(:resolution_for, "9:16")).to eq([ 1080, 1920 ])
      end

      it "defaults to 9:16 for nil" do
        expect(renderer.send(:resolution_for, nil)).to eq([ 1080, 1920 ])
      end
    end
  end
end
