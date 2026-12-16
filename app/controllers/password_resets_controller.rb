# Handles the "forgot password" flow: request a reset link via email,
# then use the tokenized link to set a new password.
class PasswordResetsController < ApplicationController
  include PasswordValidation

  layout "auth"
  before_action :find_user_by_token, only: [:edit, :update]

  # GET /forgot-password — show the form to request a reset email
  def new
  end

  # POST /forgot-password — send the reset email
  def create
    user = User.find_by(email: params[:email])

    # Guide OAuth users to their sign-in method instead of silently ignoring
    if user && user.password_digest.blank? && user.provider.present?
      redirect_to login_path, notice: t("password_resets.create.use_oauth", provider: user.provider.capitalize)
      return
    end

    if user && user.password_digest.present?
      user.generate_reset_password_token
      UserMailer.password_reset(user).deliver_later
    end

    redirect_to login_path, notice: t("password_resets.create.check_email")
  end

  # GET /reset-password?token=xxx — show the new password form
  def edit
  end

  # PATCH /reset-password — set the new password
  def update
    error = validate_password(params[:password], params[:password_confirmation])
    if error
      flash.now[:alert] = error
      render :edit, status: :unprocessable_entity
      return
    end

    @user.update!(password: params[:password], password_confirmation: params[:password_confirmation])
    @user.clear_reset_password_token!

    session[:user_id] = @user.id
    redirect_to after_login_path, notice: t("password_resets.update.success")
  end

  private

  def find_user_by_token
    @user = User.find_by(reset_password_token: params[:token])

    unless @user&.reset_password_token_valid?
      redirect_to forgot_password_path, alert: t("password_resets.edit.invalid_token")
    end
  end
end
