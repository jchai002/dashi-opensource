# Represents an SMB (small/medium business) onboarded to Dashi.
# Stores notification preferences (SMS, WhatsApp, or Telegram) and the
# knowledge base used by Brain to generate AI responses. Platform credentials
# are stored in PlatformConnection records, not on this model.
class Business < ApplicationRecord
  belongs_to :user, optional: true
  has_many :conversations, dependent: :destroy
  has_many :platform_connections, dependent: :destroy
  has_many :assistant_messages, dependent: :destroy
  has_many :cross_posts, dependent: :destroy
  has_many :ai_usage_logs, dependent: :destroy
  has_many :billing_usage_events, dependent: :destroy
  has_many :kb_suggestions, dependent: :destroy
  has_many :media_items, dependent: :destroy
  has_many :generated_posts, dependent: :destroy
  has_many :bookable_resources, dependent: :destroy
  has_many :bookings, dependent: :destroy

  KB_MAX_LENGTH = 20_000
  PLAN_TIERS = %w[free pro].freeze
  SUBSCRIPTION_STATUSES = %w[free incomplete incomplete_expired trialing active past_due canceled unpaid paused].freeze
  BILLING_CATEGORIES = %w[inbox_response content_action].freeze
  PLAN_DEFAULTS = {
    "free" => {
      monthly_ai_inbox_responses_limit: 50,
      monthly_ai_content_actions_limit: 5,
      monthly_ai_content_actions_extra: 0,
      ai_inbox_fair_use_limit: 0,
      ai_inbox_fair_use_override: false
    },
    "pro" => {
      monthly_ai_inbox_responses_limit: 0,
      monthly_ai_content_actions_limit: 100,
      monthly_ai_content_actions_extra: 0,
      ai_inbox_fair_use_limit: 5_000,
      ai_inbox_fair_use_override: false
    }
  }.freeze

  validates :name, presence: true
  validates :notification_address, uniqueness: { allow_blank: true }
  validates :knowledge_base, length: { maximum: KB_MAX_LENGTH }
  validates :sms_number, uniqueness: { allow_blank: true }
  validates :whatsapp_number, uniqueness: { allow_blank: true }
  validates :plan_tier, inclusion: { in: PLAN_TIERS }
  validates :subscription_status, inclusion: { in: SUBSCRIPTION_STATUSES }
  validates :monthly_ai_inbox_responses_limit,
            :monthly_ai_content_actions_limit,
            :monthly_ai_content_actions_extra,
            :ai_inbox_fair_use_limit,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # -- Timezone normalization -----------------------------------------------
  # The browser sends IANA identifiers (e.g. "America/Los_Angeles") but Rails
  # time_zone_select uses display names (e.g. "Pacific Time (US & Canada)").
  # Normalize on save so we store one consistent format.
  before_validation :normalize_timezone
  before_validation :normalize_phone_numbers

  # -- Billing and monthly usage -------------------------------------------

  def pro?
    plan_tier == "pro"
  end

  def subscription_active?
    subscription_status.in?(%w[free trialing active])
  end

  def apply_plan_defaults_for_tier
    return if billing_limits_overridden?

    assign_attributes(PLAN_DEFAULTS.fetch(plan_tier))
  end

  def billing_period_range
    if billing_period_started_at.present? && billing_period_ends_at.present?
      billing_period_started_at...billing_period_ends_at
    else
      zone = time_zone_object
      zone.now.beginning_of_month.utc...zone.now.next_month.beginning_of_month.utc
    end
  end

  def billing_usage_count(category)
    billing_usage_events
      .where(category: category.to_s)
      .in_period(billing_period_range)
      .sum(:quantity)
  end

  def billing_limit(category)
    case category.to_s
    when "inbox_response"
      inbox_response_enforcement_limit
    when "content_action"
      monthly_ai_content_actions_limit + monthly_ai_content_actions_extra
    else
      0
    end
  end

  def billing_display_limit(category)
    case category.to_s
    when "inbox_response"
      monthly_ai_inbox_responses_limit.zero? ? nil : monthly_ai_inbox_responses_limit
    when "content_action"
      billing_limit(category)
    end
  end

  def billing_remaining(category)
    limit = billing_limit(category)
    return nil if limit.zero?

    [limit - billing_usage_count(category), 0].max
  end

  def stripe_configured?
    ENV["STRIPE_SECRET_KEY"].present? &&
      ENV["STRIPE_PRO_PRICE_ID"].present? &&
      !ENV["STRIPE_SECRET_KEY"].include?("dummy") &&
      !ENV["STRIPE_PRO_PRICE_ID"].include?("dummy")
  end

  def update_from_stripe_subscription!(subscription)
    status = stripe_attribute(subscription, :status).to_s
    subscription_item = stripe_subscription_item(subscription)
    price = stripe_attribute(subscription_item, :price)

    active = status.in?(%w[active trialing])
    self.plan_tier = active ? "pro" : "free"
    self.subscription_status = status
    self.stripe_subscription_id = stripe_attribute(subscription, :id)
    self.stripe_customer_id = stripe_attribute(subscription, :customer) if stripe_attribute(subscription, :customer).present?
    self.stripe_price_id = stripe_attribute(price, :id) if stripe_attribute(price, :id).present?
    self.billing_period_started_at = stripe_time(stripe_subscription_period_start(subscription, subscription_item))
    self.billing_period_ends_at = stripe_time(stripe_subscription_period_end(subscription, subscription_item))
    apply_plan_defaults_for_tier
    save!
  end

  # -- Timezone helpers -----------------------------------------------------

  # Returns an ActiveSupport::TimeZone for this business, falling back to UTC.
  def time_zone_object
    tz_name = timezone.presence || "UTC"
    ActiveSupport::TimeZone[tz_name] || ActiveSupport::TimeZone["UTC"]
  end

  # -- Notification numbers ------------------------------------------------
  # Businesses store separate phone numbers for SMS and WhatsApp, and a
  # chat_id for Telegram. notification_number returns the identifier for the
  # current channel. notification_address is a legacy owner lookup field that
  # may be blank for older or manually unlinked records.

  # Loose international phone validation: optional +, 7-15 digits.
  # Allows spaces, dashes, dots, and parens as formatting.
  def self.valid_phone?(number)
    stripped = number.to_s.gsub(/[\s\-().]+/, "")
    stripped.match?(/\A\+?\d{7,15}\z/)
  end

  def notification_number
    case notification_channel
    when "telegram" then telegram_chat_id&.to_s
    when "whatsapp" then whatsapp_number.presence || sms_number
    else sms_number.presence || whatsapp_number
    end
  end

  # True when the WhatsApp session window is still open (owner replied recently).
  # WhatsApp allows free-form messages during an active session; outside the
  # window we must use a pre-approved template message.
  def whatsapp_session_active?
    whatsapp_session_expires_at.present? && whatsapp_session_expires_at.future?
  end

  # True when the owner has set up their preferred notification channel.
  # Telegram requires a linked chat_id; SMS/WhatsApp require a phone number.
  def notification_setup_complete?
    case notification_channel
    when "telegram" then telegram_chat_id.present?
    else notification_number.present?
    end
  end

  # True when the owner has saved at least one contact route, regardless of
  # which notification channel is currently selected.
  def contact_info_saved?
    sms_number.present? || whatsapp_number.present? || telegram_linked?
  end

  # Returns true if notifications can actually be delivered to the owner.
  def notifications_deliverable?
    return false unless notifications_enabled?

    case notification_channel
    when "sms" then sms_number.present?
    when "whatsapp" then whatsapp_number.present?
    when "telegram" then telegram_linked?
    else false
    end
  end

  # -- Telegram linking ----------------------------------------------------

  def telegram_linked?
    telegram_chat_id.present?
  end

  # Generate a one-time token for the Telegram deep link and persist it.
  def generate_telegram_link_token!
    token = SecureRandom.urlsafe_base64(16)
    update_column(:telegram_link_token, token)
    self.telegram_link_token = token
    token
  end

  # The deep link URL the owner clicks to open Telegram and message the bot.
  def telegram_deep_link
    bot_username = ENV.fetch("TELEGRAM_BOT_USERNAME", "DashiBot")
    "https://t.me/#{bot_username}?start=#{telegram_link_token}"
  end

  # -- Platform connection finders -----------------------------------------
  # OAuth connections (connection_type: "oauth") have API credentials and are
  # used for webhooks, DM replies, and API publishing.
  # Manual connections (connection_type: "manual") are just a handle/page-slug
  # for cross-posting via browser extension — no token, no API access.

  # Returns the OAuth Facebook connection for API operations.
  def facebook_connection
    platform_connections.active.oauth.find_by(platform: "facebook")
  end

  # Returns the Facebook connection Dashi monitors for webhooks/DMs.
  # Falls back to first OAuth connection if none is explicitly monitored.
  def monitored_facebook_connection
    platform_connections.active.oauth.where(platform: "facebook").monitored.first ||
      facebook_connection
  end

  # Returns the OAuth Instagram connection for API operations.
  def instagram_connection
    platform_connections.active.oauth.find_by(platform: "instagram")
  end

  # Returns the Instagram connection Dashi monitors for webhooks/DMs.
  # Falls back to first OAuth connection if none is explicitly monitored.
  def monitored_instagram_connection
    platform_connections.active.oauth.where(platform: "instagram").monitored.first ||
      instagram_connection
  end

  def google_connection
    platform_connections.active.oauth.find_by(platform: "google")
  end

  # Returns the default cross-posting target for a platform (OAuth or manual).
  def cross_post_connection(platform)
    platform_connections.active.where(platform: platform).default_posting_target.first ||
      platform_connections.active.find_by(platform: platform)
  end

  # -- Auto-reply modes ------------------------------------------------------
  # 0 = off (always notify owner), 1 = confident_only (auto-send HIGH),
  # 2 = all (auto-send everything)
  AUTO_REPLY_OFF = 0
  AUTO_REPLY_CONFIDENT = 1
  AUTO_REPLY_ALL = 2

  # -- Locale ----------------------------------------------------------------

  # Returns the owner's preferred locale symbol, falling back to English
  # if the stored language isn't in the available list.
  def owner_locale
    lang = preferred_language
    I18n.available_locales.include?(lang.to_sym) ? lang.to_sym : :en
  end

  # -- Onboarding ------------------------------------------------------------

  # The onboarding wizard is complete when the owner explicitly clicks "I'm done".
  # Falls back to KB length check for businesses created before the flag existed.
  def onboarding_complete?
    content_onboarding_complete?
  end

  # Mobile post generation only needs the business content profile/KB finished;
  # notification setup remains a separate web-dashboard concern.
  def content_onboarding_complete?
    onboarded_at.present? || (knowledge_base.present? && knowledge_base.length > 100)
  end

  # -- Connected? predicates -----------------------------------------------

  def facebook_connected?
    facebook_connection.present?
  end

  def instagram_connected?
    instagram_connection.present?
  end

  def google_connected?
    google_connection.present?
  end

  private

  def inbox_response_enforcement_limit
    return monthly_ai_inbox_responses_limit unless monthly_ai_inbox_responses_limit.zero?
    return 0 if ai_inbox_fair_use_override?

    ai_inbox_fair_use_limit
  end

  def stripe_time(value)
    return if value.blank?

    Time.zone.at(value.to_i)
  end

  def stripe_attribute(object, attribute)
    return if object.nil?

    if object.respond_to?(:[]) && !object.is_a?(Array)
      value = object[attribute]
      return value unless value.nil?

      value = object[attribute.to_s]
      return value unless value.nil?
    end

    object.public_send(attribute) if object.respond_to?(attribute)
  rescue NoMethodError, TypeError
    nil
  end

  def stripe_subscription_item(subscription)
    items = stripe_attribute(subscription, :items)
    data = stripe_attribute(items, :data) || items
    data.first if data.respond_to?(:first)
  end

  def stripe_subscription_period_start(subscription, subscription_item)
    stripe_attribute(subscription, :current_period_start) ||
      stripe_attribute(subscription_item, :current_period_start) ||
      stripe_attribute(subscription, :billing_cycle_anchor) ||
      stripe_attribute(subscription, :start_date)
  end

  def stripe_subscription_period_end(subscription, subscription_item)
    stripe_attribute(subscription, :current_period_end) ||
      stripe_attribute(subscription_item, :current_period_end)
  end

  # Maps IANA timezone (e.g. "America/Los_Angeles") to Rails display name
  # (e.g. "Pacific Time (US & Canada)") so time_zone_select works correctly.
  # Maps IANA timezone (e.g. "America/Los_Angeles") to Rails display name.
  # Uses hash lookups instead of iterating the full timezone list.
  def normalize_timezone
    return if timezone.blank?
    return if ActiveSupport::TimeZone[timezone]&.name == timezone

    iana_to_rails = self.class.iana_timezone_map
    self.timezone = iana_to_rails[timezone] if iana_to_rails.key?(timezone)
  end

  def self.iana_timezone_map
    @iana_timezone_map ||= ActiveSupport::TimeZone.all.each_with_object({}) do |z, map|
      map[z.tzinfo.name] ||= z.name
    end
  end

  # Strip formatting from phone numbers, keeping the + prefix and digits only.
  # The UI enforces country code selection so numbers arrive as +1XXXXXXXXXX etc.
  def normalize_phone_numbers
    self.sms_number = normalize_phone(sms_number)
    self.whatsapp_number = normalize_phone(whatsapp_number)
  end

  def normalize_phone(number)
    return number if number.blank?

    digits_only = number.gsub(/[^\d+]/, "")
    digits_only.presence
  end
end
