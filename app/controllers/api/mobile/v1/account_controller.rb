# Manages account-level settings for authenticated mobile users.
class Api::Mobile::V1::AccountController < Api::Mobile::V1::BaseController
  include PasswordValidation

  def change_email
    if current_user.admin?
      render_error("admin_email_locked", I18n.t("account.edit.admin_email_locked"), status: :forbidden)
      return
    end

    new_email = params.require(:new_email).to_s.strip.downcase

    if new_email.blank?
      render_error("email_blank", I18n.t("account.edit.email_blank"), status: :unprocessable_entity)
      return
    end

    if new_email == current_user.email
      render_error("email_same", I18n.t("account.edit.email_same"), status: :unprocessable_entity)
      return
    end

    if User.where.not(id: current_user.id).exists?(email: new_email)
      render_error("email_taken", I18n.t("account.edit.email_taken"), status: :conflict)
      return
    end

    current_user.request_email_change(new_email)
    UserMailer.email_change_confirmation(current_user).deliver_later

    render json: {
      status: "pending_email_confirmation",
      message: I18n.t("account.edit.email_confirmation_sent", email: new_email),
      profile: Mobile::ProfileSerializer.render(current_user.reload, url_options: serializer_url_options)
    }
  end

  def change_password
    if current_user.password_digest.present? && !current_user.authenticate(params[:current_password])
      render_error("current_password_incorrect", I18n.t("account.edit.current_password_incorrect"), status: :unauthorized)
      return
    end

    error = validate_password(params[:password], params[:password_confirmation])
    if error
      render_error("password_invalid", error, status: :unprocessable_entity)
      return
    end

    current_user.update!(
      password: params[:password],
      password_confirmation: params[:password_confirmation]
    )

    render json: {
      status: "password_updated",
      message: I18n.t("account.edit.password_updated"),
      profile: Mobile::ProfileSerializer.render(current_user.reload, url_options: serializer_url_options)
    }
  end

  def destroy
    if current_user.password_digest.present? && !current_user.authenticate(params[:password])
      render_error("delete_password_incorrect", I18n.t("account.edit.delete_password_incorrect"), status: :unauthorized)
      return
    end

    current_user.destroy!
    render json: { status: "account_deleted", message: I18n.t("account.edit.account_deleted") }
  end
end
