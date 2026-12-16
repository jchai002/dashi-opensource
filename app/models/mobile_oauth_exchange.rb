# Stores a one-time code that a native mobile app exchanges for a bearer session.
require "openssl"

class MobileOauthExchange < ApplicationRecord
  CODE_BYTES = 32
  DIGEST_ALGORITHM = "SHA256"
  EXPIRY = 10.minutes

  belongs_to :user

  validates :code_digest, presence: true, uniqueness: true
  validates :provider, presence: true
  validates :redirect_uri, presence: true
  validates :expires_at, presence: true

  scope :unconsumed, -> { where(consumed_at: nil) }
  scope :unexpired, -> { where(expires_at: Time.current..) }

  def self.generate_for!(user:, provider:, redirect_uri:, device_name: nil, user_agent: nil)
    raw_code = SecureRandom.urlsafe_base64(CODE_BYTES)
    exchange = create!(
      user: user,
      provider: provider,
      redirect_uri: redirect_uri,
      device_name: device_name,
      user_agent: user_agent,
      code_digest: digest_code(raw_code),
      expires_at: EXPIRY.from_now
    )

    [exchange, raw_code]
  end

  def self.find_redeemable(raw_code)
    digest = digest_code(raw_code)
    return nil if digest.blank?

    unconsumed.unexpired.find_by(code_digest: digest)
  end

  def self.digest_code(raw_code)
    return nil if raw_code.blank?

    OpenSSL::HMAC.hexdigest(DIGEST_ALGORITHM, Rails.application.secret_key_base, raw_code)
  end

  def redeem!(device_name: nil, user_agent: nil)
    with_lock do
      return nil unless redeemable?

      mobile_session, raw_token = MobileSession.generate_for!(
        user: user,
        device_name: device_name.presence || self.device_name,
        user_agent: user_agent.presence || self.user_agent
      )
      update!(consumed_at: Time.current)

      [mobile_session, raw_token]
    end
  end

  def redeemable?
    consumed_at.nil? && expires_at.future?
  end
end
