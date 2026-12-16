# Shared setup for the business dashboard view (businesses/show).
# Used by BusinessesController#show and DemoController to avoid
# duplicating query logic. Expects @business to be set before calling.
module BusinessDashboard
  extend ActiveSupport::Concern

  PER_PAGE = 20

  private

  def load_dashboard_data(messages_page: 1, comments_page: 1, reviews_page: 1)
    @inbox_usage_count = @business.billing_usage_count(:inbox_response)
    @inbox_usage_limit = @business.billing_display_limit(:inbox_response)
    @content_usage_count = @business.billing_usage_count(:content_action)
    @content_usage_limit = @business.billing_display_limit(:content_action)

    # Messages (DMs)
    msg_scope = dm_messages_scope
    @messages_count = msg_scope.count
    @recent_messages = msg_scope.limit(PER_PAGE).offset((messages_page - 1) * PER_PAGE)
    @messages_page = messages_page
    @messages_total_pages = (@messages_count.to_f / PER_PAGE).ceil

    # Google reviews
    review_scope = google_reviews_scope
    @reviews_count = review_scope.count
    @google_reviews = review_scope.limit(PER_PAGE).offset((reviews_page - 1) * PER_PAGE)
    @reviews_page = reviews_page
    @reviews_total_pages = (@reviews_count.to_f / PER_PAGE).ceil

    # Comments
    comments_scope = comment_messages_scope
    @comments_count = comments_scope.count
    @comments = comments_scope.limit(PER_PAGE).offset((comments_page - 1) * PER_PAGE)
    @comments_page = comments_page
    @comments_total_pages = (@comments_count.to_f / PER_PAGE).ceil

    @upcoming_bookings = if @business.bookable_resources.active.exists?
                           @business.bookings.confirmed.upcoming
                             .includes(:bookable_resource)
                             .order(:starts_at)
                             .limit(5)
                         else
                           []
                         end
  end

  def dm_messages_scope
    Message.for_business(@business)
      .where.not(conversations: { platform: "google" })
      .where(conversations: { conversation_type: :direct_message })
      .where("messages.ai_draft IS NOT NULL OR messages.status IN (?)",
             [Message.statuses[:pending_draft], Message.statuses[:revising], Message.statuses[:no_response]])
      .order(created_at: :desc)
      .includes(conversation: :business)
  end

  def google_reviews_scope
    @business.conversations
      .where(platform: "google")
      .includes(:messages)
      .order(created_at: :desc)
  end

  def comment_messages_scope
    Message.for_business(@business)
      .where(conversations: { conversation_type: :comment })
      .where("messages.ai_draft IS NOT NULL OR messages.status IN (?)",
             [Message.statuses[:pending_draft], Message.statuses[:revising], Message.statuses[:no_response]])
      .order(created_at: :desc)
      .includes(conversation: :business)
  end
end
