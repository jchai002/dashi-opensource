# Handles the first step of onboarding — collecting the owner's preferred
# notification channel (SMS, WhatsApp, or Telegram). Once complete, redirects
# to the Business Assistant for the AI-powered KB chat.
class OnboardingController < ApplicationController
  before_action :require_auth
  before_action :redirect_completed_notification_setup, only: :show
  layout "onboarding"

  # GET /onboarding — show notification setup
  def show
    prepare_telegram_link
    render :notification_setup
  end

  # PATCH /onboarding/setup_notifications — save channel preference + phone number
  def setup_notifications
    channel = params[:notification_channel]

    if channel == "telegram"
      setup_telegram_channel
    else
      setup_phone_channel(channel)
    end
  end

  # GET /onboarding/telegram_status — JSON polling endpoint for Telegram linking
  def telegram_status
    linked = current_business.telegram_linked?
    render json: {
      linked: linked,
      message: linked ? t("onboarding.notification_setup.telegram_linked") : nil
    }
  end

  private

  def setup_phone_channel(channel)
    phone = params[:phone_number]&.strip

    if phone.blank?
      flash.now[:alert] = t("onboarding.notification_setup.phone_required")
      render :notification_setup, status: :unprocessable_entity
      return
    end

    unless Business.valid_phone?(phone)
      flash.now[:alert] = t("businesses.edit.phone_format_hint")
      render :notification_setup, status: :unprocessable_entity
      return
    end

    if channel == "sms" && !phone.start_with?("+1")
      flash.now[:alert] = t("businesses.edit.sms_us_only_warning")
      render :notification_setup, status: :unprocessable_entity
      return
    end

    attrs = { notification_channel: channel }
    if channel == "whatsapp"
      attrs[:whatsapp_number] = phone
    else
      attrs[:sms_number] = phone
    end
    attrs[:notification_address] = phone

    if current_business.update(attrs)
      redirect_to business_assistant_path
    else
      flash.now[:alert] = current_business.errors.full_messages.join(", ")
      render :notification_setup, status: :unprocessable_entity
    end
  end

  def setup_telegram_channel
    current_business.update!(notification_channel: "telegram")

    if current_business.telegram_linked?
      redirect_to business_assistant_path
      return
    end

    current_business.update!(notification_address: "telegram:pending:#{current_business.id}")

    prepare_telegram_link
    render :notification_setup, status: :unprocessable_entity
  end

  def prepare_telegram_link
    return if current_business.telegram_linked?

    unless current_business.telegram_link_token.present?
      current_business.generate_telegram_link_token!
    end
    @telegram_deep_link = current_business.telegram_deep_link
  end

  def redirect_completed_notification_setup
    return unless current_business&.contact_info_saved?

    redirect_to after_login_path
  end
end
