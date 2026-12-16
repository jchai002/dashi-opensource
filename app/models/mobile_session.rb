# Represents a stateless mobile app session authenticated by a bearer token digest.
require "openssl"

class MobileSession < ApplicationRecord
  TOKEN_BYTES = 32
  DIGEST_ALGORITHM = "SHA256"

  belongs_to :user

  validates :token_digest, presence: true, uniqueness: true

  scope :active, -> { where(revoked_at: nil) }
  scope :revoked, -> { where.not(revoked_at: nil) }

  def self.generate_for!(user:, device_name: nil, user_agent: nil)
    raw_token = SecureRandom.urlsafe_base64(TOKEN_BYTES)
    session = create!(
      user: user,
      token_digest: digest_token(raw_token),
      device_name: device_name,
      user_agent: user_agent,
      last_used_at: Time.current
    )

    [session, raw_token]
  end

  def self.find_by_raw_token(raw_token)
    digest = digest_token(raw_token)
    return nil if digest.blank?

    active.find_by(token_digest: digest)
  end

  def self.digest_token(raw_token)
    return nil if raw_token.blank?

    OpenSSL::HMAC.hexdigest(DIGEST_ALGORITHM, Rails.application.secret_key_base, raw_token)
  end

  def active?
    revoked_at.nil?
  end

  def revoke!
    update!(revoked_at: Time.current)
  end

  def touch_used!
    touch(:last_used_at)
  end
end
