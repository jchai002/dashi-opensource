# Shared HMAC-SHA256 webhook signature verification for Meta platform webhooks.
# Used by Facebook, Instagram, and WhatsApp webhook controllers.
#
# Usage:
#   include WebhookSignatureVerification
#   valid_hub_signature?(secret)  # => true/false
module WebhookSignatureVerification
  extend ActiveSupport::Concern

  private

  # Validates the X-Hub-Signature-256 header against the request body.
  # Returns true if the HMAC matches, false otherwise.
  def valid_hub_signature?(secret)
    signature = request.headers["X-Hub-Signature-256"]
    return false if signature.blank?

    expected = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, request.raw_post)}"
    ActiveSupport::SecurityUtils.secure_compare(expected, signature)
  end
end
