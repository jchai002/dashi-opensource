# Extracts platform asset IDs from raw user input (URLs, handles, numeric IDs).
#
# Facebook and Instagram connections can be created manually by pasting a URL
# or typing a page name / handle. This service normalizes that input into a
# [asset_id, display_name] tuple that PlatformConnectionsController persists.
#
# Extracted from PlatformConnectionsController so the parsing logic is testable
# in isolation and reusable from other entry points (e.g. bulk import).
class PlatformIdentifierParser
  # Parses a Facebook page URL, numeric ID, or slug.
  #
  # Returns [asset_id, name] or nil if the input is invalid.
  #
  # Examples:
  #   parse_facebook("https://www.facebook.com/profile.php?id=81531376566572")
  #     → ["81531376566572", nil]
  #   parse_facebook("https://www.facebook.com/ExampleCafe")
  #     → ["ExampleCafe", "ExampleCafe"]
  #   parse_facebook("81531376566572")
  #     → ["81531376566572", nil]
  def self.parse_facebook(raw)
    if url?(raw)
      # Reject non-Facebook URLs (e.g. Instagram links pasted into the FB field)
      return nil unless raw.match?(%r{facebook\.com}i)

      # URL with ?id= param
      if (match = raw.match(/[?&]id=(\d+)/))
        return [match[1], nil]
      end
      # URL with path like /PageName or /pages/Category/PageName
      if (match = raw.match(%r{facebook\.com/(?:pages/[^/]+/)?([^/?&#]+)}i))
        slug = match[1]
        return nil if %w[profile.php groups events].include?(slug.downcase)
        return [slug, slug]
      end
    else
      # Raw ID (numeric) or page slug
      cleaned = raw.gsub(/\s/, "")
      return [cleaned, nil] if cleaned.present?
    end
    nil
  end

  # Parses an Instagram URL, @handle, or bare username.
  #
  # Returns [asset_id, name] or nil if the input is invalid.
  #
  # Examples:
  #   parse_instagram("https://www.instagram.com/examplecafe/")
  #     → ["examplecafe", "@examplecafe"]
  #   parse_instagram("@examplecafe")
  #     → ["examplecafe", "@examplecafe"]
  #   parse_instagram("examplecafe")
  #     → ["examplecafe", "@examplecafe"]
  def self.parse_instagram(raw)
    if url?(raw)
      # Reject non-Instagram URLs (e.g. Facebook links pasted into the IG field)
      return nil unless raw.match?(%r{instagram\.com}i)

      if (match = raw.match(%r{instagram\.com/([^/?&#]+)}i))
        handle = match[1].downcase
        return nil if %w[explore reels stories accounts].include?(handle)
        return [handle, "@#{handle}"]
      end
    else
      # Raw handle, strip @ if present
      cleaned = raw.delete("@").strip.downcase
      return [cleaned, "@#{cleaned}"] if cleaned.present?
    end
    nil
  end

  # Returns true if the input looks like a URL (starts with http:// or https://)
  def self.url?(raw)
    raw.match?(%r{\Ahttps?://}i)
  end
  private_class_method :url?
end
