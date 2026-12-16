# Authenticates mobile users with native Sign in with Apple credentials.
class Api::Mobile::V1::AppleSessionsController < Api::Mobile::V1::BaseController
  skip_before_action :authenticate_mobile_session!, only: :create

  def create
    claims = Mobile::AppleIdentityTokenVerifier.new(identity_token: params.require(:identity_token)).verify!
    user = find_or_create_apple_user!(claims)
    return unless user
    ensure_business_for(user)

    session, raw_token = MobileSession.generate_for!(
      user: user,
      device_name: params[:device_name],
      user_agent: request.user_agent
    )

    render json: authenticated_payload(session: session, raw_token: raw_token), status: :ok
  rescue Mobile::AppleIdentityTokenVerifier::VerificationError
    render_error("apple_login_failed", status: :unauthorized)
  end

  private

  def find_or_create_apple_user!(claims)
    apple_uid = claims.fetch("sub")
    user = User.find_by(provider: "apple", uid: apple_uid)
    return update_existing_user!(user, claims) if user

    email = apple_email(claims)
    unless email
      render_error("apple_email_missing", status: :unprocessable_entity)
      return nil
    end

    user = User.where("LOWER(email) = ?", email.downcase).first
    return update_existing_user!(user, claims) if user

    User.create!(
      provider: "apple",
      uid: apple_uid,
      email: email.downcase,
      name: apple_name,
      confirmed_at: Time.current
    )
  rescue ActiveRecord::RecordInvalid => e
    render_validation_errors(e.record)
    nil
  end

  def update_existing_user!(user, claims)
    user.update!(
      provider: "apple",
      uid: claims.fetch("sub"),
      name: apple_name.presence || user.name,
      confirmed_at: user.confirmed_at || Time.current
    )
    user
  end

  def apple_email(claims)
    params[:email].presence || claims["email"].presence
  end

  def apple_name
    full_name = params[:full_name] || {}
    [full_name[:given_name], full_name[:family_name]].compact_blank.join(" ").presence ||
      full_name[:nickname].presence
  end

  def authenticated_payload(session:, raw_token:)
    {
      authenticated: true,
      token_type: "Bearer",
      token: raw_token,
      mobile_session: {
        id: session.id,
        device_name: session.device_name,
        last_used_at: session.last_used_at&.iso8601,
        created_at: session.created_at&.iso8601
      },
      profile: Mobile::ProfileSerializer.render(session.user, url_options: serializer_url_options)
    }
  end

  def ensure_business_for(user)
    return if user.business

    Business.create!(
      user: user,
      name: user.name.presence || "My Business",
      owner_name: user.name,
      notification_address: unique_notification_address_for(user),
      timezone: "UTC"
    )
  end

  def unique_notification_address_for(user)
    return user.email unless Business.exists?(notification_address: user.email)

    "#{user.uid}+#{user.email}"
  end
end
