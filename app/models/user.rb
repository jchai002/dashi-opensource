# Represents a business owner who signs in via OAuth (Google/Facebook) or
# email/password. Each user owns one business. For OAuth users, provider+uid
# identifies the social account. For email users, provider="email" and uid=email.
class User < ApplicationRecord
  has_one :business, dependent: :destroy
  has_many :mobile_sessions, dependent: :destroy
  has_many :mobile_oauth_exchanges, dependent: :destroy

  # bcrypt password hashing — validations: false so OAuth users skip password checks
  has_secure_password validations: false

  # Signed, tamper-proof token for QR code login. Expires after 30 days.
  # No migration needed — Rails signs the user ID + purpose + expiry.
  generates_token_for :qr_login

  validates :email, presence: true, uniqueness: true
  validates :provider, presence: true
  validates :uid, presence: true, uniqueness: { scope: :provider }
  validates :password, presence: true, length: { minimum: 8 }, on: :create, if: :email_provider?
  validates :password_confirmation, presence: true, on: :create, if: :email_provider?
  validate :passwords_must_match, on: :create, if: :email_provider?

  # Find or create a user from an OmniAuth auth hash.
  # Called from SessionsController#create after successful OAuth callback.
  # If an email-provider user exists with the same email, upgrades them
  # to OAuth so they keep their existing business and data.
  def self.from_omniauth(auth)
    # Existing OAuth user — return immediately
    user = find_by(provider: auth.provider, uid: auth.uid)
    return user if user

    # Existing email-provider user — upgrade to OAuth
    user = find_by(email: auth.info.email)
    if user
      user.update!(provider: auth.provider, uid: auth.uid,
                   name: auth.info.name || user.name,
                   avatar_url: auth.info.image)
      return user
    end

    # Brand new user
    create!(provider: auth.provider, uid: auth.uid,
            email: auth.info.email, name: auth.info.name,
            avatar_url: auth.info.image)
  rescue ActiveRecord::RecordNotUnique
    # Race condition: another request created the same user between our
    # find_by and create!. Retry the lookup.
    find_by(provider: auth.provider, uid: auth.uid) ||
      find_by(email: auth.info.email)
  end

  def email_provider?
    provider == "email"
  end

  def admin?
    admin == true
  end

  def confirmed?
    confirmed_at.present?
  end

  # Generates a secure token for email confirmation and persists it.
  def generate_confirmation_token
    self.confirmation_token = SecureRandom.urlsafe_base64(32)
    save!
    confirmation_token
  end

  # Marks the user's email as confirmed and clears the token.
  def confirm!
    update!(confirmed_at: Time.current, confirmation_token: nil)
  end

  # Generates a password reset token valid for 2 hours.
  def generate_reset_password_token
    self.reset_password_token = SecureRandom.urlsafe_base64(32)
    self.reset_password_sent_at = Time.current
    save!
    reset_password_token
  end

  # Returns true if the reset token was generated less than 2 hours ago.
  def reset_password_token_valid?
    reset_password_sent_at.present? && reset_password_sent_at > 2.hours.ago
  end

  # Clears reset token after a successful password change.
  def clear_reset_password_token!
    update!(reset_password_token: nil, reset_password_sent_at: nil)
  end

  # Stores the new email and sends a confirmation link. The email only
  # changes once the user clicks the link in confirm_new_email!.
  def request_email_change(new_email)
    self.unconfirmed_email = new_email
    generate_confirmation_token
  end

  # Swaps the confirmed email with the pending unconfirmed_email.
  def confirm_new_email!
    update!(
      email: unconfirmed_email,
      uid: (email_provider? ? unconfirmed_email : uid),
      unconfirmed_email: nil,
      confirmation_token: nil
    )
  end

  private

  def passwords_must_match
    return unless password.present? && password_confirmation.present?
    errors.add(:password_confirmation, "doesn't match Password") if password != password_confirmation
  end
end
