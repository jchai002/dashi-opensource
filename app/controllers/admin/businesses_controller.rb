# Admin view for a single business — shows AI/billing usage and lets admins
# adjust plan limits and Stripe subscription metadata.
module Admin
  class BusinessesController < ApplicationController
    LIMIT_OVERRIDE_FIELDS = %w[
      monthly_ai_inbox_responses_limit
      monthly_ai_content_actions_limit
      monthly_ai_content_actions_extra
      ai_inbox_fair_use_limit
      ai_inbox_fair_use_override
    ].freeze

    before_action :require_admin
    before_action :set_business

    def show
      @usage_logs = @business.ai_usage_logs.order(created_at: :desc).limit(50)
      @billing_usage_events = @business.billing_usage_events.order(created_at: :desc).limit(50)
      @calls_today = AIUsageLog.today_for(@business).count
      @cost_today = AIUsageLog.today_for(@business).sum(:cost_cents)
      @calls_month = @business.ai_usage_logs.where("created_at >= ?", Time.current.beginning_of_month).count
      @cost_month = @business.ai_usage_logs.where("created_at >= ?", Time.current.beginning_of_month).sum(:cost_cents)
      @inbox_used = @business.billing_usage_count(:inbox_response)
      @content_used = @business.billing_usage_count(:content_action)
    end

    def update
      @business.assign_attributes(business_params)
      if params.dig(:business, :apply_plan_defaults) == "1"
        @business.billing_limits_overridden = false
        @business.apply_plan_defaults_for_tier
      elsif limit_values_changed?
        @business.billing_limits_overridden = true
      end

      if @business.save
        redirect_to admin_business_path(@business), notice: t("admin.businesses.limit_updated")
      else
        redirect_to admin_business_path(@business), alert: t("admin.businesses.limit_update_failed")
      end
    end

    private

    def set_business
      @business = Business.find(params[:id])
    end

    def business_params
      params.require(:business).permit(
        :plan_tier,
        :subscription_status,
        :stripe_customer_id,
        :stripe_subscription_id,
        :stripe_price_id,
        :billing_period_started_at,
        :billing_period_ends_at,
        :monthly_ai_inbox_responses_limit,
        :monthly_ai_content_actions_limit,
        :monthly_ai_content_actions_extra,
        :ai_inbox_fair_use_limit,
        :ai_inbox_fair_use_override,
        :billing_limits_overridden
      )
    end

    def limit_values_changed?
      (@business.changed & LIMIT_OVERRIDE_FIELDS).any?
    end
  end
end
