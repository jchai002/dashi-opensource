# Composes the mobile profile payload from account, business, onboarding, and flags.
module Mobile
  class ProfileSerializer < BaseSerializer
    def initialize(user, url_options: {})
      @user = user
      @business = user.business
      @url_options = url_options
    end

    def as_json
      {
        user: UserSerializer.render(user),
        business: BusinessSerializer.render(business),
        onboarding: onboarding_state,
        feature_flags: feature_flags
      }
    end

    private

    attr_reader :user, :business, :url_options

    def onboarding_state
      {
        account_complete: account_complete?,
        business_created: business.present?,
        content_complete: business&.content_onboarding_complete? || false,
        next_step: next_step
      }
    end

    def account_complete?
      !user.email_provider? || user.confirmed?
    end

    def next_step
      return "create_business" unless business
      return "content_onboarding" unless business.content_onboarding_complete?

      "ready"
    end

    def feature_flags
      {
        account_creation: true,
        knowledge_base_onboarding: true,
        media_upload: true,
        ai_post_generation: true,
        camera_roll_download: true,
        direct_publishing: false
      }
    end
  end
end
