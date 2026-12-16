# Creates email/password accounts for mobile clients and starts email confirmation.
class Api::Mobile::V1::RegistrationsController < Api::Mobile::V1::BaseController
  skip_before_action :authenticate_mobile_session!, only: :create

  def create
    email = normalized_email

    if (existing = email_user_for(email))
      handle_existing_email_user(existing)
      return
    end

    if oauth_user_exists?(email)
      render_error("oauth_account_exists", status: :conflict)
      return
    end

    user = User.new(registration_attributes(email))

    if user.save
      send_confirmation(user)
      render json: pending_confirmation_payload(user), status: :created
    else
      render_validation_errors(user)
    end
  end

  private

  def handle_existing_email_user(user)
    if user.confirmed?
      render_error("email_taken", status: :conflict)
    else
      send_confirmation(user)
      render json: pending_confirmation_payload(user, resent: true), status: :accepted
    end
  end

  def registration_attributes(email)
    attrs = params.permit(:name, :password, :password_confirmation).to_h
    attrs.merge(
      email: email,
      uid: email,
      provider: "email"
    )
  end

  def normalized_email
    params.require(:email).to_s.strip.downcase
  end

  def email_user_for(email)
    User.where(provider: "email").where("LOWER(email) = ?", email).first
  end

  def oauth_user_exists?(email)
    User.where.not(provider: "email").where("LOWER(email) = ?", email).exists?
  end

  def send_confirmation(user)
    user.generate_confirmation_token
    UserMailer.confirmation(user).deliver_later
  end

  def pending_confirmation_payload(user, resent: false)
    {
      status: "pending_confirmation",
      confirmation_required: true,
      confirmation_email_sent: true,
      resent: resent,
      user: Mobile::UserSerializer.render(user)
    }
  end
end
