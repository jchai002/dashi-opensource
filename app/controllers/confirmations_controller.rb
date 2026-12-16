# Handles email confirmation via a tokenized link sent by UserMailer.
# Supports both initial signup confirmation and email change confirmation.
class ConfirmationsController < ApplicationController
  def show
    user = User.find_by(confirmation_token: params[:token])

    unless user
      redirect_to login_path, alert: t("flash.invalid_confirmation_link")
      return
    end

    # Email change confirmation — swap to the new email
    if user.unconfirmed_email.present?
      user.confirm_new_email!
      session[:user_id] = user.id
      redirect_to edit_account_path, notice: t("account.edit.email_changed")
      return
    end

    # Initial signup confirmation
    user.confirm!

    # Create a business for the newly confirmed user
    unless user.business
      Business.create!(
        user: user,
        name: user.name || "My Business",
        notification_address: user.email,
        timezone: browser_timezone
      )
    end

    session[:user_id] = user.id
    redirect_to after_login_path, notice: t("flash.email_confirmed")
  end
end
