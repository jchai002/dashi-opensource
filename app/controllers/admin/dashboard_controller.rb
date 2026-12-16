# Admin dashboard — shows aggregate AI usage stats and per-business monthly
# billing usage. Only accessible to admin users.
module Admin
  class DashboardController < ApplicationController
    before_action :require_admin

    def index
      @businesses = Business.includes(:user).order(:name)

      # Batch-load recent AI logs (covers all possible "beginning of today" across
      # timezones) in a single query, then filter per-business timezone in Ruby.
      # Replaces the N+1 loop that called AIUsageLog.today_for(biz) per business.
      recent_logs = AIUsageLog.where(business_id: @businesses.select(:id))
                              .where("created_at >= ?", 26.hours.ago)
                              .select(:business_id, :cost_cents, :created_at)
      logs_by_business = recent_logs.group_by(&:business_id)

      @biz_today = {}
      @businesses.each do |biz|
        cutoff = biz.time_zone_object.now.beginning_of_day.utc
        today_logs = (logs_by_business[biz.id] || []).select { |l| l.created_at >= cutoff }
        @biz_today[biz.id] = { calls: today_logs.size, cost: today_logs.sum(&:cost_cents) }
      end

      @total_calls_today = @biz_today.values.sum { |v| v[:calls] }
      @total_cost_today = @biz_today.values.sum { |v| v[:cost] }
      @total_calls_month = AIUsageLog.where("created_at >= ?", Time.current.beginning_of_month).count
      @total_cost_month = AIUsageLog.where("created_at >= ?", Time.current.beginning_of_month).sum(:cost_cents)
      @biz_billing = @businesses.each_with_object({}) do |biz, memo|
        memo[biz.id] = {
          inbox: biz.billing_usage_count(:inbox_response),
          inbox_limit: biz.billing_display_limit(:inbox_response),
          content: biz.billing_usage_count(:content_action),
          content_limit: biz.billing_display_limit(:content_action)
        }
      end
    end
  end
end
