# Exposes the shared onboarding assistant chat as isolated mobile JSON endpoints.
class Api::Mobile::V1::AssistantMessagesController < Api::Mobile::V1::BaseController
  before_action :require_business!

  def index
    ensure_onboarding_started!

    render json: {
      messages: serialized_messages,
      profile: Mobile::ProfileSerializer.render(current_user, url_options: serializer_url_options)
    }
  end

  def create
    content = DocumentContentExtractor.extract(
      text: params[:content].presence || params[:text],
      files: params[:files]
    )

    if content.blank?
      render_error("blank_message", "Send a message, upload a document, or share a website URL.", status: :bad_request)
      return
    end

    ai_message = onboarding_service.reply(current_business, content, channel: "mobile")
    user_message = current_business.assistant_messages.where(role: "user").order(:created_at).last

    render json: {
      user_message: Mobile::AssistantMessageSerializer.render(user_message),
      assistant_message: Mobile::AssistantMessageSerializer.render(ai_message),
      messages: serialized_messages,
      profile: Mobile::ProfileSerializer.render(current_user.reload, url_options: serializer_url_options)
    }, status: :created
  rescue StandardError => e
    Rails.logger.error "[MobileOnboardingAgent] #{e.class}: #{e.message}"
    render_error("assistant_unavailable", "Dashi could not process that message. Please try again.", status: :service_unavailable)
  end

  private

  def require_business!
    return if current_business

    render_error("business_required", "Create a business profile before starting onboarding.", status: :conflict)
  end

  def ensure_onboarding_started!
    return unless current_business.assistant_messages.empty?

    onboarding_service.start(current_business, channel: "mobile")
    current_business.assistant_messages.reload
  end

  def serialized_messages
    Mobile::AssistantMessageSerializer.render_collection(display_messages)
  end

  def display_messages
    messages = current_business.assistant_messages.chronological.to_a
    messages.shift if messages.first&.role == "user"
    messages
  end

  def onboarding_service
    @onboarding_service ||= OnboardingAgentService.new
  end
end
