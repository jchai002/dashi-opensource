# Viewing conversations and their messages.
# Read-only — conversations are created automatically by inbound adapters.
# Scoped to the current user's business.
class ConversationsController < ApplicationController
  before_action :require_auth

  def index
    @conversations = current_business.conversations
      .includes(:business, :messages)
      .order(updated_at: :desc)
      .limit(50)
  end

  def show
    @conversation = current_business.conversations.find(params[:id])
    @messages = @conversation.messages.order(created_at: :asc)
  end
end
