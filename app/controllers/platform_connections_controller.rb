# Handles manual platform connections — users paste a Facebook Page URL/ID
# or Instagram handle/URL instead of going through OAuth. Creates a
# PlatformConnection without credentials (no API access, but enough for
# the extension to match content to the right business).
#
# If the user later OAuths, Oauth::MetaController / Oauth::InstagramController
# will find_or_initialize_by the platform_asset_id and upgrade it with tokens.
class PlatformConnectionsController < ApplicationController
  before_action :require_auth

  # POST /platform_connections
  # Params: platform ("facebook" | "instagram"), identifier (URL or ID/handle)
  def create
    business = current_business
    platform = params[:platform]
    raw = params[:identifier].to_s.strip

    unless %w[facebook instagram].include?(platform)
      return flash_response(business, t("platform_connections.invalid_platform"), :alert)
    end

    if raw.blank?
      return flash_response(business, t("platform_connections.blank_identifier"), :alert)
    end

    asset_id, name = parse_identifier(platform, raw)

    unless asset_id
      return flash_response(business, t("platform_connections.invalid_identifier", platform: platform.capitalize), :alert)
    end

    # OAuth stores numeric user_id as platform_asset_id while manual entry
    # uses the username/slug. Check credentials for a username match to avoid
    # creating duplicates when a page was already connected via OAuth.
    existing_active = business.platform_connections.active.find_by(platform: platform, platform_asset_id: asset_id) ||
                      find_by_credential_match(business, platform, asset_id)

    if existing_active
      return flash_response(business, t("platform_connections.already_connected", platform: platform.capitalize), :alert)
    end

    # Reactivate a revoked connection for the same asset instead of creating
    # a duplicate (the [platform, platform_asset_id] unique index prevents it).
    conn = PlatformConnection.find_by(platform: platform, platform_asset_id: asset_id) ||
           PlatformConnection.new(platform: platform, platform_asset_id: asset_id)
    conn.business = business
    conn.status = "active"
    conn.connection_type = "manual"
    conn.credentials_blob = nil if conn.persisted? # clear stale OAuth tokens
    conn.default_posting_target = true unless business.platform_connections.active.where(platform: platform, default_posting_target: true).exists?
    conn.credentials = (conn.credentials || {}).merge("name" => name) if name.present?
    conn.save!

    flash_response(business, t("platform_connections.connected", platform: platform.capitalize), :notice)
  end

  # DELETE /platform_connections/:id
  # Only manually-added connections can be removed here. OAuth connections
  # must be disconnected via the OAuth flow on the business page.
  def destroy
    business = current_business
    conn = business.platform_connections.find(params[:id])
    if conn.oauth?
      return flash_response(business, t("platform_connections.remove_oauth_hint"), :alert)
    end
    platform = conn.platform
    was_default = conn.default_posting_target?
    conn.destroy!

    PlatformConnection.promote_next_default!(business, platform) if was_default

    flash_response(business, t("platform_connections.disconnected", platform: platform.capitalize), :notice)
  end

  # PATCH /platform_connections/:id
  # Allows editing the identifier for a manual connection
  def update
    business = current_business
    conn = business.platform_connections.find(params[:id])
    raw = params[:identifier].to_s.strip

    if raw.blank?
      return flash_response(business, t("platform_connections.blank_identifier"), :alert)
    end

    asset_id, name = parse_identifier(conn.platform, raw)

    unless asset_id
      return flash_response(business, t("platform_connections.invalid_identifier", platform: conn.platform.capitalize), :alert)
    end

    conn.platform_asset_id = asset_id
    conn.credentials = (conn.credentials || {}).merge("name" => name) if name.present?
    conn.save!

    flash_response(business, t("platform_connections.updated", platform: conn.platform.capitalize), :notice)
  end

  private

  # Responds with turbo_stream (replace card + toast) or HTML redirect.
  def flash_response(business, message, type)
    toast_type = type == :alert ? "error" : "success"

    respond_to do |format|
      format.turbo_stream do
        @business = business
        @fb_conns = business.platform_connections.active.where(platform: "facebook").order(:id).to_a
        @ig_conns = business.platform_connections.active.where(platform: "instagram").order(:id).to_a
        @flash_message = message
        @flash_type = toast_type
        render turbo_stream: [
          turbo_stream.update("edit_platform_connections",
            partial: "businesses/platform_connections_card_wrapper",
            locals: { business: business, fb_conns: @fb_conns, ig_conns: @ig_conns }),
          turbo_stream.append("async_flash",
            partial: "businesses/toast",
            locals: { message: message, type: toast_type })
        ]
      end
      format.html do
        flash_key = type == :alert ? :alert : :notice
        redirect_to edit_business_path(business), flash_key => message
      end
    end
  end

  # Finds an existing OAuth-connected page by matching the manually entered
  # slug/username against stored credentials. OAuth stores numeric IDs as
  # platform_asset_id, so a slug-based lookup on that field alone would miss it.
  def find_by_credential_match(business, platform, asset_id)
    key = platform == "instagram" ? "username" : "name"
    business.platform_connections.where(platform: platform).detect do |c|
      c.credentials&.dig(key)&.delete("@")&.downcase == asset_id.downcase
    end
  end

  # Delegates to PlatformIdentifierParser service for URL/handle/ID parsing.
  def parse_identifier(platform, raw)
    case platform
    when "facebook"
      PlatformIdentifierParser.parse_facebook(raw)
    when "instagram"
      PlatformIdentifierParser.parse_instagram(raw)
    end
  end
end
