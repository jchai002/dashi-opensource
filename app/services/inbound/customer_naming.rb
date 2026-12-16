# Shared helper for generating stable fallback names from platform sender IDs.
# Included by messaging and comment adapters so unnamed customers are
# distinguishable (e.g. "Customer #a3f2") without duplicating the logic.
module Inbound
  module CustomerNaming
    private

    def anonymous_name(sender_id)
      tag = Digest::SHA256.hexdigest(sender_id.to_s)[0, 4]
      "Customer ##{tag}"
    end
  end
end
