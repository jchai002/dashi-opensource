# Verifies chat message display parsing shared by web and mobile assistant UIs.
require "rails_helper"

RSpec.describe AssistantMessageDisplay do
  describe ".parts" do
    it "returns plain text unchanged when there are no extracted attachments" do
      expect(described_class.parts("We serve ramen")).to eq(
        text: "We serve ramen",
        document_count: 0,
        url_count: 0
      )
    end

    it "hides extracted website and document content behind summary counts" do
      content = <<~TEXT
        Here is our info

        Here's content from my website:

        Hours and menu

        Here's my uploaded document:

        Price list
      TEXT

      expect(described_class.parts(content)).to eq(
        text: "Here is our info",
        document_count: 1,
        url_count: 1
      )
    end

    it "counts fallback extraction messages without showing the long payload" do
      content = "See this\n\n[Shared a link to https://example.com but content could not be fetched]\n\n[Uploaded menu.pdf but no text could be extracted]"

      expect(described_class.parts(content)).to eq(
        text: "See this",
        document_count: 1,
        url_count: 1
      )
    end
  end
end
