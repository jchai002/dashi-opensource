require "rails_helper"

RSpec.describe ParseContentJob, type: :job do
  let(:mock_downloader) { instance_double(ContentBridge::MediaDownloader) }

  before do
    allow(ContentBridge::MediaDownloader).to receive(:new).and_return(mock_downloader)
    allow(mock_downloader).to receive(:download).and_return([])
  end

  describe "pre-structured data (no AI needed)" do
    let(:item) { create(:cross_post) }

    it "parses directly from extension data without calling AI" do
      expect(ContentBridge::Parser).not_to receive(:new)

      ParseContentJob.perform_now(item.id)
      item.reload

      expect(item).to be_parsed
      expect(item.parsed_content["title"]).to eq("湾区最好吃的川菜馆")
      expect(item.parsed_content["body"]).to include("回锅肉超正宗")
      expect(item.parsed_content["hashtags"]).to eq(%w[湾区美食 川菜])
      expect(item.parsed_content["author"]).to eq("美食探店小王")
      expect(item.ai_provider).to be_nil
    end

    it "collects image URLs from extension data" do
      ParseContentJob.perform_now(item.id)

      expect(mock_downloader).to have_received(:download).with(
        array_including("https://cdn.xhscdn.com/img001.jpg", "https://cdn.xhscdn.com/img002.jpg"),
        item
      )
    end

    it "strips # prefix from hashtags" do
      item.update!(raw_data: item.raw_data.merge("hashtags" => ["#food", "travel", "#湾区"]))

      ParseContentJob.perform_now(item.id)
      item.reload

      expect(item.parsed_content["hashtags"]).to eq(%w[food travel 湾区])
    end

    it "includes source_url for video notes (for yt-dlp)" do
      item.update!(raw_data: item.raw_data.merge(
        "note_type" => "video",
        "videos" => ["blob:https://www.xiaohongshu.com/abc"],
        "source_url" => "https://www.xiaohongshu.com/explore/abc123"
      ))

      ParseContentJob.perform_now(item.id)

      expect(mock_downloader).to have_received(:download).with(
        array_including("https://www.xiaohongshu.com/explore/abc123"),
        item
      )
    end

    it "filters out blob: video URLs" do
      item.update!(raw_data: item.raw_data.merge(
        "videos" => ["blob:https://www.xiaohongshu.com/abc"]
      ))

      ParseContentJob.perform_now(item.id)

      expect(mock_downloader).to have_received(:download).with(
        satisfy { |urls| urls.none? { |u| u.start_with?("blob:") } },
        item
      )
    end
  end

  describe "AI fallback" do
    let(:parser_result) do
      ContentBridge::Parser::Result.new(
        title: "Recovered Title",
        body: "Recovered body text",
        hashtags: %w[recovered],
        author: "Author",
        media_urls: ["https://cdn.xhscdn.com/recovered.jpg"],
        ai_response: AI::Response.new(
          text: "{}",
          model: "gemini-2.5-flash-lite",
          latency_ms: 1200,
          input_tokens: 580,
          output_tokens: 350,
          cost_cents: 0.02
        )
      )
    end

    let(:mock_parser) { instance_double(ContentBridge::Parser) }

    before do
      allow(ContentBridge::Parser).to receive(:new).and_return(mock_parser)
      allow(mock_parser).to receive(:parse).and_return(parser_result)
    end

    it "calls AI when title and body are both empty" do
      item = create(:cross_post, raw_data: {
        "title" => "",
        "body" => "",
        "hashtags" => [],
        "note_type" => "text",
        "images" => [],
        "videos" => [],
        "raw_html" => "<div>some content</div>"
      })

      ParseContentJob.perform_now(item.id)
      item.reload

      expect(mock_parser).to have_received(:parse)
      expect(item.parsed_content["title"]).to eq("Recovered Title")
      expect(item.ai_provider).to eq("gemini-2.5-flash-lite")
    end

    it "calls AI when video note has no downloadable media" do
      item = create(:cross_post, raw_data: {
        "title" => "My Video",
        "body" => "Check this out",
        "hashtags" => [],
        "note_type" => "video",
        "images" => [],
        "videos" => ["blob:https://www.xiaohongshu.com/abc"],
        "thumbnails" => [],
        "raw_html" => "<div>video content</div>"
      })

      ParseContentJob.perform_now(item.id)

      expect(mock_parser).to have_received(:parse)
    end

    it "does not call AI when video note has source_url for yt-dlp" do
      item = create(:cross_post, raw_data: {
        "title" => "My Video",
        "body" => "Check this out",
        "hashtags" => [],
        "note_type" => "video",
        "images" => [],
        "videos" => ["blob:https://www.xiaohongshu.com/abc"],
        "thumbnails" => [],
        "source_url" => "https://www.xiaohongshu.com/explore/abc123"
      })

      expect(ContentBridge::Parser).not_to receive(:new)

      ParseContentJob.perform_now(item.id)
    end

    it "prefers extension data over AI when both exist" do
      item = create(:cross_post, raw_data: {
        "title" => "Extension Title",
        "body" => "",
        "hashtags" => [],
        "note_type" => "image",
        "images" => [],
        "videos" => [],
        "raw_html" => "<div>content</div>"
      })

      ParseContentJob.perform_now(item.id)
      item.reload

      # Title comes from extension, body from AI
      expect(item.parsed_content["title"]).to eq("Extension Title")
      expect(item.parsed_content["body"]).to eq("Recovered body text")
    end
  end

  describe "status guards" do
    it "does nothing if item is not pending" do
      item = create(:cross_post, :parsed)

      ParseContentJob.perform_now(item.id)

      expect(mock_downloader).not_to have_received(:download)
    end

    it "transitions through parsing status" do
      item = create(:cross_post)

      allow(mock_downloader).to receive(:download) do
        expect(item.reload).to be_parsing
        []
      end

      ParseContentJob.perform_now(item.id)
    end

    it "marks item as failed when an error occurs" do
      item = create(:cross_post)
      allow(mock_downloader).to receive(:download).and_raise(RuntimeError, "download error")

      expect { ParseContentJob.perform_now(item.id) }.to raise_error(RuntimeError)
      expect(item.reload).to be_failed
    end
  end
end
