require "rails_helper"

RSpec.describe VideoGenerator::Renderer do
  let(:renderer) { described_class.new }

  describe "private render input helpers" do
    it "passes browser-renderable image formats through unchanged" do
      photo = attachment_double(filename: "photo.jpg", content_type: "image/jpeg", data: "jpeg-bytes")

      upload = renderer.send(:renderable_photo_upload, photo)

      expect(upload).to include(
        body: "jpeg-bytes",
        content_type: "image/jpeg",
        extension: ".jpg"
      )
    end

    it "converts HEIC photos to JPEG before uploading to Remotion" do
      photo = attachment_double(filename: "photo.heic", content_type: "image/heic", data: "heic-bytes")
      converted = Tempfile.new([ "converted", ".jpg" ])
      converted.binmode
      converted.write("jpeg-bytes")
      converted.flush
      allow(renderer).to receive(:convert_to_jpeg).with(photo).and_return(converted)

      upload = renderer.send(:renderable_photo_upload, photo)

      expect(upload).to include(
        body: "jpeg-bytes",
        content_type: "image/jpeg",
        extension: ".jpg"
      )
    ensure
      converted&.close!
    end
  end

  def attachment_double(filename:, content_type:, data:)
    double(
      "photo_attachment",
      filename: ActiveStorage::Filename.new(filename),
      blob: instance_double(ActiveStorage::Blob, content_type: content_type),
      download: data
    )
  end
end
