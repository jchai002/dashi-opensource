# Sends transactional emails related to user accounts:
# signup confirmation, password reset, and email change confirmation.
class UserMailer < ApplicationMailer
  def confirmation(user)
    @user = user
    @confirmation_url = confirm_url(token: user.confirmation_token)
    mail(to: user.email, subject: "Confirm your Dashi account")
  end

  def password_reset(user)
    @user = user
    @reset_url = reset_password_url(token: user.reset_password_token)
    mail(to: user.email, subject: "Reset your Dashi password")
  end

  def email_change_confirmation(user)
    @user = user
    @confirmation_url = confirm_url(token: user.confirmation_token)
    mail(to: user.unconfirmed_email, subject: "Confirm your new email for Dashi")
  end
end
