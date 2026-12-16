# Serializes business profile and content onboarding state for mobile clients.
module Mobile
  class BusinessSerializer < BaseSerializer
    def initialize(business)
      @business = business
    end

    def as_json
      {
        id: business.id,
        name: business.name,
        owner_name: business.owner_name,
        preferred_language: business.preferred_language,
        timezone: business.timezone,
        knowledge_base: business.knowledge_base,
        content_onboarding_complete: business.content_onboarding_complete?,
        content_onboarding_completed_at: timestamp(business.onboarded_at),
        knowledge_base_present: business.knowledge_base.present?,
        knowledge_base_length: business.knowledge_base.to_s.length,
        created_at: timestamp(business.created_at),
        updated_at: timestamp(business.updated_at)
      }
    end

    private

    attr_reader :business
  end
end
