require "rails_helper"

RSpec.describe ContentBridge::MediaDownloader do
  let(:downloader) { described_class.new }
  let(:item) { create(:cross_post) }

  let(:image_body) { "fake-image-binary-data" }
  let(:video_body) { "fake-video-binary-data" }

  describe "#download" do
    context "with successful image downloads" do
      before do
        stub_request(:get, "https://cdn.example.com/img001.jpg")
          .to_return(status: 200, body: image_body, headers: { "Content-Type" => "image/jpeg" })
        stub_request(:get, "https://cdn.example.com/img002.png")
          .to_return(status: 200, body: image_body, headers: { "Content-Type" => "image/png" })
      end

      it "attaches media to the item" do
        urls = ["https://cdn.example.com/img001.jpg", "https://cdn.example.com/img002.png"]
        downloader.download(urls, item)

        expect(item.media.count).to eq(2)
      end

      it "returns filenames of downloaded media" do
        urls = ["https://cdn.example.com/img001.jpg"]
        result = downloader.download(urls, item)

        expect(result).to eq(["img001.jpg"])
      end

      it "sets correct content type on attachments" do
        downloader.download(["https://cdn.example.com/img001.jpg"], item)

        expect(item.media.first.content_type).to eq("image/jpeg")
      end
    end

    context "with a direct video file URL" do
      before do
        stub_request(:get, "https://cdn.example.com/video001.mp4")
          .to_return(status: 200, body: video_body, headers: { "Content-Type" => "video/mp4" })
      end

      it "downloads via HTTP (not yt-dlp) and attaches video" do
        downloader.download(["https://cdn.example.com/video001.mp4"], item)

        expect(item.media.count).to eq(1)
        expect(item.media.first.content_type).to eq("video/mp4")
      end
    end

    context "with a redirect" do
      before do
        stub_request(:get, "https://cdn.example.com/redirect")
          .to_return(status: 302, headers: { "Location" => "https://cdn.example.com/img001.jpg" })
        stub_request(:get, "https://cdn.example.com/img001.jpg")
          .to_return(status: 200, body: image_body)
      end

      it "follows one redirect and downloads" do
        downloader.download(["https://cdn.example.com/redirect"], item)

        expect(item.media.count).to eq(1)
      end
    end

    context "when download fails with 404" do
      before do
        stub_request(:get, "https://cdn.example.com/missing.jpg")
          .to_return(status: 404, body: "Not Found")
      end

      it "skips the failed URL without raising" do
        result = downloader.download(["https://cdn.example.com/missing.jpg"], item)

        expect(result).to eq([])
        expect(item.media.count).to eq(0)
      end
    end

    context "when download fails with network error" do
      before do
        stub_request(:get, "https://cdn.example.com/timeout.jpg")
          .to_timeout
      end

      it "skips the failed URL without raising" do
        result = downloader.download(["https://cdn.example.com/timeout.jpg"], item)

        expect(result).to eq([])
        expect(item.media.count).to eq(0)
      end
    end

    context "with mixed success and failure" do
      before do
        stub_request(:get, "https://cdn.example.com/good.jpg")
          .to_return(status: 200, body: image_body)
        stub_request(:get, "https://cdn.example.com/bad.jpg")
          .to_return(status: 500, body: "Server Error")
        stub_request(:get, "https://cdn.example.com/also-good.png")
          .to_return(status: 200, body: image_body)
      end

      it "downloads what it can and skips failures" do
        urls = [
          "https://cdn.example.com/good.jpg",
          "https://cdn.example.com/bad.jpg",
          "https://cdn.example.com/also-good.png"
        ]
        result = downloader.download(urls, item)

        expect(result).to eq(["good.jpg", "also-good.png"])
        expect(item.media.count).to eq(2)
      end
    end

    context "with blank or nil URLs" do
      it "skips blank URLs" do
        result = downloader.download(["", nil, "  "], item)

        expect(result).to eq([])
      end

      it "handles nil input" do
        result = downloader.download(nil, item)

        expect(result).to eq([])
      end
    end
  end

  describe "yt-dlp integration" do
    context "with a Xiaohongshu page URL" do
      let(:xhs_url) { "https://www.xiaohongshu.com/explore/abc123" }

      it "detects Xiaohongshu URLs as yt-dlp targets" do
        expect(downloader.send(:ytdlp_url?, xhs_url)).to be true
      end

      it "does not treat direct .mp4 URLs on Xiaohongshu as yt-dlp targets" do
        direct_url = "https://www.xiaohongshu.com/videos/abc123.mp4"
        expect(downloader.send(:ytdlp_url?, direct_url)).to be false
      end

      context "when yt-dlp is available" do
        before do
          allow(downloader).to receive(:ytdlp_available?).and_return(true)
          allow(downloader).to receive(:ytdlp_path).and_return("yt-dlp")
        end

        it "downloads video with yt-dlp and attaches to item" do
          # Simulate yt-dlp writing a file to the temp directory
          allow(Open3).to receive(:capture3) do |*args|
            # Find the output template path from the -o argument
            o_index = args.index("-o")
            template = args[o_index + 1]
            output_path = template.sub("%(id)s", "abc123").sub("%(ext)s", "mp4")

            # Write fake video data to the expected output path
            File.write(output_path, video_body)

            ["", "", instance_double(Process::Status, success?: true)]
          end

          result = downloader.download([xhs_url], item)

          expect(result).to eq(["abc123.mp4"])
          expect(item.media.count).to eq(1)
          expect(item.media.first.content_type).to eq("video/mp4")
        end

        it "passes correct arguments to yt-dlp" do
          allow(Open3).to receive(:capture3) do |*args|
            expect(args.first).to include("yt-dlp")
            expect(args).to include("--no-playlist", "-f", "best", "--no-warnings", xhs_url)

            o_index = args.index("-o")
            template = args[o_index + 1]
            output_path = template.sub("%(id)s", "abc123").sub("%(ext)s", "mp4")
            File.write(output_path, video_body)

            ["", "", instance_double(Process::Status, success?: true)]
          end

          downloader.download([xhs_url], item)
        end

        it "skips gracefully when yt-dlp fails" do
          allow(Open3).to receive(:capture3).and_return(
            ["", "ERROR: Unable to extract video", instance_double(Process::Status, success?: false)]
          )

          result = downloader.download([xhs_url], item)

          expect(result).to eq([])
          expect(item.media.count).to eq(0)
        end

        it "skips gracefully when yt-dlp produces no output" do
          allow(Open3).to receive(:capture3).and_return(
            ["", "", instance_double(Process::Status, success?: true)]
          )

          result = downloader.download([xhs_url], item)

          expect(result).to eq([])
        end
      end

      context "when yt-dlp is not installed" do
        before do
          allow(downloader).to receive(:ytdlp_available?).and_return(false)
        end

        it "skips the URL without raising" do
          result = downloader.download([xhs_url], item)

          expect(result).to eq([])
          expect(item.media.count).to eq(0)
        end
      end
    end

    context "with a Douyin page URL" do
      let(:douyin_url) { "https://www.douyin.com/video/7123456789" }

      it "detects Douyin URLs as yt-dlp targets" do
        expect(downloader.send(:ytdlp_url?, douyin_url)).to be true
      end
    end

    context "with non-platform URLs" do
      it "does not route CDN URLs through yt-dlp" do
        expect(downloader.send(:ytdlp_url?, "https://cdn.example.com/img.jpg")).to be false
      end

      it "does not route generic video URLs through yt-dlp" do
        expect(downloader.send(:ytdlp_url?, "https://videos.example.com/clip.mp4")).to be false
      end
    end
  end
end
