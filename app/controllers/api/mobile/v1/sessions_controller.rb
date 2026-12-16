# Authenticates mobile clients and manages bearer-token session lifecycle.
class Api::Mobile::V1::SessionsController < Api::Mobile::V1::BaseController
  skip_before_action :authenticate_mobile_session!, only: :create

  def show
    render json: authenticated_payload
  end

  def create
    user = find_password_user
    return unless user
    return unless authenticate_user(user)
    return unless confirmed_email_user?(user)

    session, raw_token = MobileSession.generate_for!(
      user: user,
      device_name: params[:device_name],
      user_agent: request.user_agent
    )

    render json: authenticated_payload(session: session, raw_token: raw_token), status: :ok
  end

  def destroy
    current_mobile_session.revoke!
    render json: { status: "logged_out" }
  end

  private

  def find_password_user
    email = params.require(:email).to_s.strip.downcase
    user = User.where(provider: "email").where("LOWER(email) = ?", email).first
    user ||= User.where.not(provider: "email")
      .where.not(password_digest: nil)
      .where("LOWER(email) = ?", email)
      .first

    return user if user

    if (oauth_user = User.where.not(provider: "email").where("LOWER(email) = ?", email).first)
      render_error(
        "oauth_provider_required",
        status: :unauthorized,
        provider: oauth_user.provider.capitalize
      )
    else
      render_error("invalid_credentials", status: :unauthorized)
    end

    nil
  end

  def authenticate_user(user)
    return true if user.authenticate(params.require(:password))

    render_error("invalid_credentials", status: :unauthorized)
    false
  end

  def confirmed_email_user?(user)
    return true unless user.email_provider?
    return true if user.confirmed?

    user.generate_confirmation_token
    UserMailer.confirmation(user).deliver_later
    render_error("email_unconfirmed", status: :forbidden)
    false
  end

  def authenticated_payload(session: current_mobile_session, raw_token: nil)
    payload = {
      authenticated: true,
      token_type: "Bearer",
      mobile_session: mobile_session_payload(session),
      profile: Mobile::ProfileSerializer.render(current_user_for_payload(session), url_options: serializer_url_options)
    }
    payload[:token] = raw_token if raw_token.present?
    payload
  end

  def current_user_for_payload(session)
    session.user
  end

  def mobile_session_payload(session)
    {
      id: session.id,
      device_name: session.device_name,
      last_used_at: session.last_used_at&.iso8601,
      created_at: session.created_at&.iso8601
    }
  end
end
