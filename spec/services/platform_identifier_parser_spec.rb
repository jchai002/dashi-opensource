require "rails_helper"

RSpec.describe PlatformIdentifierParser do
  describe ".parse_facebook" do
    it "extracts numeric ID from profile.php URL" do
      result = described_class.parse_facebook("https://www.facebook.com/profile.php?id=81531376566572")
      expect(result).to eq(["81531376566572", nil])
    end

    it "extracts slug from a standard page URL" do
      result = described_class.parse_facebook("https://www.facebook.com/ExampleCafe")
      expect(result).to eq(["ExampleCafe", "ExampleCafe"])
    end

    it "extracts slug from a /pages/ category URL" do
      result = described_class.parse_facebook("https://www.facebook.com/pages/Mattresses/ExampleCafe")
      expect(result).to eq(["ExampleCafe", "ExampleCafe"])
    end

    it "passes through a plain numeric ID" do
      result = described_class.parse_facebook("81531376566572")
      expect(result).to eq(["81531376566572", nil])
    end

    it "passes through a plain page slug" do
      result = described_class.parse_facebook("ExampleCafe")
      expect(result).to eq(["ExampleCafe", nil])
    end

    it "rejects non-Facebook URLs" do
      result = described_class.parse_facebook("https://www.instagram.com/examplecafe/")
      expect(result).to be_nil
    end

    it "rejects reserved Facebook paths like groups" do
      result = described_class.parse_facebook("https://www.facebook.com/groups")
      expect(result).to be_nil
    end

    it "strips query params and fragments from slug URLs" do
      result = described_class.parse_facebook("https://www.facebook.com/ExampleCafe?ref=bookmarks#section")
      expect(result).to eq(["ExampleCafe", "ExampleCafe"])
    end

    it "returns nil for blank non-URL input" do
      result = described_class.parse_facebook("   ")
      expect(result).to be_nil
    end
  end

  describe ".parse_instagram" do
    it "extracts handle from an Instagram URL" do
      result = described_class.parse_instagram("https://www.instagram.com/examplecafe/")
      expect(result).to eq(["examplecafe", "@examplecafe"])
    end

    it "extracts handle from an Instagram URL without trailing slash" do
      result = described_class.parse_instagram("https://www.instagram.com/ExampleCafe")
      expect(result).to eq(["examplecafe", "@examplecafe"])
    end

    it "strips @ from a raw handle" do
      result = described_class.parse_instagram("@examplecafe")
      expect(result).to eq(["examplecafe", "@examplecafe"])
    end

    it "passes through a bare username" do
      result = described_class.parse_instagram("examplecafe")
      expect(result).to eq(["examplecafe", "@examplecafe"])
    end

    it "downcases mixed-case input" do
      result = described_class.parse_instagram("ExampleCafe")
      expect(result).to eq(["examplecafe", "@examplecafe"])
    end

    it "rejects non-Instagram URLs" do
      result = described_class.parse_instagram("https://www.facebook.com/ExampleCafe")
      expect(result).to be_nil
    end

    it "rejects reserved Instagram paths like explore" do
      result = described_class.parse_instagram("https://www.instagram.com/explore")
      expect(result).to be_nil
    end

    it "returns nil for blank non-URL input" do
      result = described_class.parse_instagram("  ")
      expect(result).to be_nil
    end
  end
end
