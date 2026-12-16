# Handles email/password signup. Creates a user with provider="email",
# generates a confirmation token, and sends a confirmation email.
# The user cannot sign in until they confirm their email.
class RegistrationsController < ApplicationController
  layout "auth"

  def new
    redirect_to after_login_path if logged_in?
  end

  def create
    user = User.new(
      email: params[:email],
      password: params[:password],
      password_confirmation: params[:password_confirmation],
      name: params[:name],
      provider: "email",
      uid: params[:email]
    )

    # If unconfirmed user with same email exists, resend confirmation
    existing = User.find_by(provider: "email", email: params[:email])
    if existing && !existing.confirmed?
      existing.generate_confirmation_token
      UserMailer.confirmation(existing).deliver_later
      redirect_to login_path, notice: t("flash.check_email_confirm")
      return
    end

    if user.save
      user.generate_confirmation_token
      UserMailer.confirmation(user).deliver_later
      redirect_to login_path, notice: t("flash.check_email_confirm")
    else
      flash.now[:alert] = user.errors.full_messages.join(", ")
      render :new, status: :unprocessable_entity
    end
  end
end
