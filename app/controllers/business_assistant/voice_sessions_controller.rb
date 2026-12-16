# Issues short-lived voice credentials to authenticated onboarding owners.
# Browser audio and transcript persistence are implemented in later steps.
class BusinessAssistant::VoiceSessionsController < ApplicationController
  before_action :prevent_caching
  before_action :require_auth

  def create
    result = Onboarding::VoiceSessionService.new.create(user: current_user, business: current_business)
    render json: result, status: :created
  rescue Onboarding::VoiceSessionService::Error => error
    status = error.code == :not_eligible ? :forbidden : :conflict
    render json: { error: { code: error.code } }, status: status
  rescue AI::Providers::GeminiLiveProvider::ProvisioningError
    render json: { error: { code: "voice_unavailable" } }, status: :service_unavailable
  end

  private

  def prevent_caching
    response.headers["Cache-Control"] = "no-store"
  end
end
