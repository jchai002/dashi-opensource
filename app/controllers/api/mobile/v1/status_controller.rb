# Returns a minimal authenticated payload for mobile clients and auth smoke tests.
class Api::Mobile::V1::StatusController < Api::Mobile::V1::BaseController
  def show
    render json: {
      ok: true,
      user: {
        id: current_user.id,
        email: current_user.email,
        name: current_user.name
      },
      business: current_business_payload
    }
  end

  private

  def current_business_payload
    return nil unless current_business

    {
      id: current_business.id,
      name: current_business.name,
      onboarding_complete: current_business.onboarding_complete?
    }
  end
end
