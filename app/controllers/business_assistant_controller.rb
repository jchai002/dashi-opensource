# Drives the Business Assistant chat UI — an AI-powered conversation for
# building and maintaining the knowledge base and temporary notes.
# Available after notification setup is complete. Supports text messages,
# document uploads (PDF, DOCX, XLSX, CSV, TXT, MD), and website URLs.
class BusinessAssistantController < ApplicationController
  before_action :require_auth
  layout "business_assistant"

  # GET /business_assistant — show the chat interface
  def show

    if current_business.assistant_messages.empty?
      OnboardingAgentService.new.start(current_business)
    end

    # Skip the seed message ("Hi, I'd like to set up...") — it's a technical
    # necessity for the AI but not a real user message worth displaying.
    @messages = current_business.assistant_messages.chronological
    @messages = @messages.offset(1) if @messages.first&.role == "user" && @messages.first.channel != "voice"
  end

  # POST /business_assistant — user sends a message (text, file, or both)
  def create
    content = build_content_from_params
    return head(:bad_request) if content.blank?

    service = OnboardingAgentService.new
    # Prevent double-submit within 10 seconds
    @user_message = current_business.assistant_messages
      .where(role: "user", content: content)
      .where("created_at > ?", 10.seconds.ago)
      .first
    unless @user_message
      @ai_message = service.reply(current_business, content)
      @user_message = current_business.assistant_messages.where(role: "user").order(:created_at).last
    end

    @business = current_business.reload

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to business_assistant_path }
    end
  rescue StandardError => e
    Rails.logger.error "[OnboardingAgent] #{e.class}: #{e.message}"
    msg = e.message.match?(/503|overloaded|high demand/i) ? t("flash.ai_temporarily_unavailable") : t("common.error")
    redirect_to business_assistant_path, alert: msg
  end

  # PATCH /business_assistant/complete — mark onboarding done, go to dashboard
  def complete
    current_business.update!(onboarded_at: Time.current) unless current_business.onboarded_at?
    redirect_to business_path(current_business), notice: t("flash.business_ready")
  end

  private

  # Delegate content extraction (URLs, files, text) to the service.
  def build_content_from_params
    DocumentContentExtractor.extract(
      text: params[:content],
      files: params[:files]
    )
  end
end
