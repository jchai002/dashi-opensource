# Serializes owner account fields needed by the mobile app.
module Mobile
  class UserSerializer < BaseSerializer
    def initialize(user)
      @user = user
    end

    def as_json
      {
        id: user.id,
        email: user.email,
        name: user.name,
        avatar_url: user.avatar_url,
        provider: user.provider,
        confirmed: user.confirmed?,
        has_password: user.password_digest.present?,
        unconfirmed_email: user.unconfirmed_email,
        admin: user.admin?,
        created_at: timestamp(user.created_at),
        updated_at: timestamp(user.updated_at)
      }
    end

    private

    attr_reader :user
  end
end
