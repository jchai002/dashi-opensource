# Represents a single platform asset (Facebook Page, Instagram account, Google
# Business Profile) connected to a Business. Stores platform-specific credentials
# in an encrypted JSON blob so we don't leak tokens to columns or logs.
#
# Two types of connections:
# - oauth: Has API credentials (access_token). Used for webhooks, DM replies,
#   and API publishing. Created via OAuth flow.
# - manual: Just a handle or page slug. Used for cross-posting via browser
#   extension. Created by the user entering a URL or handle.
#
# Two independent flags control behavior:
# - monitored: This connection receives webhooks/DMs. Only meaningful for OAuth.
# - default_posting_target: This is the default target for cross-posting.
class PlatformConnection < ApplicationRecord
  PLATFORMS = %w[facebook instagram google].freeze
  CONNECTION_TYPES = %w[oauth manual].freeze

  belongs_to :business

  encrypts :credentials_blob

  validates :platform, presence: true, inclusion: { in: PLATFORMS }
  validates :platform_asset_id, presence: true, uniqueness: { scope: :platform }
  validates :status, presence: true
  validates :connection_type, presence: true, inclusion: { in: CONNECTION_TYPES }

  scope :active, -> { where(status: "active") }
  scope :oauth, -> { where(connection_type: "oauth") }
  scope :manual, -> { where(connection_type: "manual") }
  scope :monitored, -> { where(monitored: true) }
  scope :default_posting_target, -> { where(default_posting_target: true) }
  scope :for_platform, ->(platform) { where(platform: platform) }

  def oauth? = connection_type == "oauth"
  def manual? = connection_type == "manual"

  # Transfers conversations from the old business to the new one when a
  # connection is reassigned via OAuth. Ensures history follows the connection.
  def transfer_conversations_to!(new_business)
    return unless persisted? && business_id != new_business.id

    business.conversations.where(platform: platform).update_all(business_id: new_business.id)
  end

  # If no active connection for the given platform is the cross-post default,
  # promotes the first active one. Called after disconnect/revoke.
  def self.promote_next_default!(business, platform)
    return if business.platform_connections.active.for_platform(platform).default_posting_target.exists?

    next_conn = business.platform_connections.active.for_platform(platform).first
    next_conn&.update!(default_posting_target: true)
  end

  # Sets this connection as monitored for webhooks/DMs within its
  # business+platform, clearing the flag on all siblings. Only one
  # connection per business+platform should be monitored at a time.
  def set_as_monitored!
    transaction do
      business.platform_connections.where(platform: platform).update_all(monitored: false)
      update!(monitored: true)
    end
  end

  # Sets this connection as the cross-post default for its business+platform,
  # clearing the flag on all siblings.
  def set_as_default_posting_target!
    transaction do
      business.platform_connections.where(platform: platform).update_all(default_posting_target: false)
      update!(default_posting_target: true)
    end
  end

  # -- Credential helpers --------------------------------------------------

  def credentials
    return {} if credentials_blob.blank?
    JSON.parse(credentials_blob)
  rescue JSON::ParserError => e
    Rails.logger.error "[PlatformConnection##{id}] Corrupted credentials_blob: #{e.message}"
    {}
  end

  def credentials=(hash)
    self.credentials_blob = hash.to_json
  end

  def access_token
    credentials["access_token"]
  end

  def refresh_token
    credentials["refresh_token"]
  end

  def update_access_token!(new_token)
    merged = credentials.merge("access_token" => new_token)
    update!(credentials_blob: merged.to_json)
  end

  # Marks this connection as revoked. Revoked connections are excluded by
  # the `active` scope, so all webhook processing and API calls stop.
  def revoke!
    update!(status: "revoked", monitored: false, default_posting_target: false)
  end
end
