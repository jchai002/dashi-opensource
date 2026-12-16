# Records completed voice exchanges in the same conversation as typed chat.
# Only owner statements feed fact extraction; no second model reply is generated.
class BusinessAssistant::VoiceTranscriptsController < ApplicationController
  before_action :require_auth

  def create
    @user_message = Onboarding::VoiceTranscriptService.new.save(user: current_user, business: current_business,
      content: params[:content], assistant_content: params[:assistant_content], turn_id: params[:turn_id], interrupted: params[:interrupted])
    @ai_message = current_business.assistant_messages.where(role: "assistant", channel: "voice")
      .where("tool_data ->> 'voice_reply_to' = ?", @user_message.id.to_s).first
    @business = current_business.reload
    stream = render_to_string(template: "business_assistant/voice_transcripts/create", formats: [:turbo_stream], layout: false)
    render json: { message_id: @user_message.id, stream: stream }, status: :created
  rescue Onboarding::VoiceTranscriptService::InvalidTranscript
    render json: { error: { code: "invalid_transcript" } }, status: :unprocessable_content
  rescue Onboarding::VoiceTranscriptService::NotEligible
    render json: { error: { code: "not_eligible" } }, status: :forbidden
  rescue StandardError => error
    Rails.error.report(error, handled: true, source: "onboarding.voice")
    render json: { error: { code: "voice_save_failed" } }, status: :service_unavailable
  end
end
