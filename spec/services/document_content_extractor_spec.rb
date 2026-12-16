require "rails_helper"

RSpec.describe DocumentContentExtractor do
  let(:crawler) { instance_double(WebsiteCrawler) }

  before do
    allow(WebsiteCrawler).to receive(:new).and_return(crawler)
  end

  describe ".extract" do
    context "with plain text (no URLs, no files)" do
      it "returns the text as-is" do
        result = described_class.extract(text: "We serve Thai food in Oakland")
        expect(result).to eq("We serve Thai food in Oakland")
      end

      it "strips leading and trailing whitespace" do
        result = described_class.extract(text: "  hello world  ")
        expect(result).to eq("hello world")
      end
    end

    context "with blank input" do
      it "returns nil for nil text and no files" do
        expect(described_class.extract(text: nil)).to be_nil
      end

      it "returns nil for empty string and no files" do
        expect(described_class.extract(text: "")).to be_nil
      end

      it "returns nil for whitespace-only text and no files" do
        expect(described_class.extract(text: "   ")).to be_nil
      end
    end

    context "with URLs in the text" do
      it "crawls the URL and includes the crawled content" do
        allow(crawler).to receive(:crawl).with("https://example.com").and_return("Example page content")

        result = described_class.extract(text: "Check out https://example.com")
        expect(result).to include("Check out https://example.com")
        expect(result).to include("Here's content from my website:\n\nExample page content")
      end

      it "includes a fallback message when crawling fails" do
        allow(crawler).to receive(:crawl).with("https://broken.com").and_return(nil)

        result = described_class.extract(text: "See https://broken.com")
        expect(result).to include("[Shared a link to https://broken.com but content could not be fetched]")
      end

      it "deduplicates repeated URLs" do
        allow(crawler).to receive(:crawl).with("https://example.com").and_return("content")

        described_class.extract(text: "https://example.com and https://example.com again")
        expect(crawler).to have_received(:crawl).once
      end

      it "strips trailing punctuation from URLs" do
        allow(crawler).to receive(:crawl).with("https://example.com/menu").and_return("menu content")

        result = described_class.extract(text: "Our menu: https://example.com/menu.")
        expect(result).to include("Here's content from my website:\n\nmenu content")
      end
    end

    context "with uploaded files" do
      let(:file) do
        instance_double(
          ActionDispatch::Http::UploadedFile,
          original_filename: "menu.pdf"
        )
      end

      it "extracts document content and includes it" do
        allow(DocumentExtractor).to receive(:call).with(file).and_return("PDF text content")

        result = described_class.extract(text: "Here is my menu", files: [file])
        expect(result).to include("Here is my menu")
        expect(result).to include("Here's my uploaded document:\n\nPDF text content")
      end

      it "includes a fallback message when extraction fails" do
        allow(DocumentExtractor).to receive(:call).with(file).and_return(nil)

        result = described_class.extract(text: "Attached", files: [file])
        expect(result).to include("[Uploaded menu.pdf but no text could be extracted]")
      end

      it "works with files and no text" do
        allow(DocumentExtractor).to receive(:call).with(file).and_return("doc content")

        result = described_class.extract(text: nil, files: [file])
        expect(result).to eq("Here's my uploaded document:\n\ndoc content")
      end

      it "skips blank entries in the files array" do
        allow(DocumentExtractor).to receive(:call).with(file).and_return("content")

        result = described_class.extract(text: nil, files: [nil, "", file])
        expect(result).to include("Here's my uploaded document:\n\ncontent")
        expect(DocumentExtractor).to have_received(:call).once
      end
    end

    context "with text, URLs, and files combined" do
      let(:file) do
        instance_double(
          ActionDispatch::Http::UploadedFile,
          original_filename: "info.docx"
        )
      end

      it "combines all content sources" do
        allow(crawler).to receive(:crawl).with("https://mybiz.com").and_return("website text")
        allow(DocumentExtractor).to receive(:call).with(file).and_return("document text")

        result = described_class.extract(text: "Visit https://mybiz.com", files: [file])

        # Text comes first, then URL content, then document
        expect(result).to include("Visit https://mybiz.com")
        expect(result).to include("Here's content from my website:\n\nwebsite text")
        expect(result).to include("Here's my uploaded document:\n\ndocument text")
      end
    end
  end
end
