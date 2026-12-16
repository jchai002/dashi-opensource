# Shared password validation logic for controllers that accept new passwords
# (PasswordResetsController and AccountController). Returns an error message
# string if validation fails, or nil if the password is acceptable.
module PasswordValidation
  extend ActiveSupport::Concern

  private

  def validate_password(password, confirmation)
    if password.blank?
      I18n.t("account.edit.password_blank")
    elsif password.length < 8
      I18n.t("account.edit.password_too_short")
    elsif password != confirmation
      I18n.t("account.edit.password_mismatch")
    end
  end
end
