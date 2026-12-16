# Returns the authenticated mobile user's profile and app readiness state.
class Api::Mobile::V1::ProfileController < Api::Mobile::V1::BaseController
  def show
    render json: Mobile::ProfileSerializer.render(current_user, url_options: serializer_url_options)
  end

  def complete_onboarding
    unless current_business
      render_error("business_required", "Create a business profile before completing onboarding.", status: :conflict)
      return
    end

    current_business.update!(onboarded_at: Time.current) unless current_business.onboarded_at?
    render json: Mobile::ProfileSerializer.render(current_user.reload, url_options: serializer_url_options)
  end
end
