# Account-level settings for the current user — password changes,
# UI language preferences, and other per-user (not per-business) config.
class AccountController < ApplicationController
  include PasswordValidation

  before_action :require_auth

  def edit
  end

  # PATCH /account/password
  # Handles both changing an existing password (email users) and setting a new
  # one for the first time (OAuth users who want email/password as a fallback).
  def change_password
    user = current_user

    # OAuth users setting a password for the first time — no current password required
    has_existing_password = user.password_digest.present?

    if has_existing_password
      unless user.authenticate(params[:current_password])
        redirect_to edit_account_path(error_section: "password"), alert: t("account.edit.current_password_incorrect")
        return
      end
    end

    error = validate_password(params[:password], params[:password_confirmation])
    if error
      redirect_to edit_account_path(error_section: "password"), alert: error
      return
    end

    # For OAuth users, also set provider to "email" and uid so they can log in with email
    if !user.email_provider?
      user.update!(password: params[:password], password_confirmation: params[:password_confirmation])
    else
      user.update!(password: params[:password], password_confirmation: params[:password_confirmation])
    end

    redirect_to edit_account_path, notice: t("account.edit.password_updated")
  end

  # DELETE /account
  # Permanently deletes the user account and all associated data.
  # Requires password confirmation for users with a password set.
  def destroy
    user = current_user

    if user.password_digest.present?
      unless user.authenticate(params[:password])
        redirect_to edit_account_path(error_section: "delete"), alert: t("account.edit.delete_password_incorrect")
        return
      end
    end

    # Destroy business (cascades to conversations, messages, platform_connections, cross_posts)
    user.business&.destroy
    user.destroy
    reset_session
    redirect_to login_path, notice: t("account.edit.account_deleted")
  end

  # PATCH /account/change_email
  # Stores the new email as unconfirmed and sends a confirmation link.
  # Admin users cannot change their email — it's hardcoded for security.
  def change_email
    if current_user.admin?
      redirect_to edit_account_path, alert: t("account.edit.admin_email_locked")
      return
    end

    new_email = params[:new_email]&.strip&.downcase

    if new_email.blank?
      redirect_to edit_account_path(error_section: "email"), alert: t("account.edit.email_blank")
      return
    end

    if new_email == current_user.email
      redirect_to edit_account_path(error_section: "email"), alert: t("account.edit.email_same")
      return
    end

    if User.where.not(id: current_user.id).exists?(email: new_email)
      redirect_to edit_account_path(error_section: "email"), alert: t("account.edit.email_taken")
      return
    end

    current_user.request_email_change(new_email)
    UserMailer.email_change_confirmation(current_user).deliver_later
    redirect_to edit_account_path, notice: t("account.edit.email_confirmation_sent", email: new_email)
  end
end
