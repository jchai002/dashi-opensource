# Handles accept/reject of KB update suggestions from the business settings page.
# Suggestions are created by AnalyzeEditJob when the owner edits an AI draft.
class KbSuggestionsController < ApplicationController
  before_action :require_auth
  before_action :set_suggestion

  # POST /kb_suggestions/:id/accept
  def accept
    @suggestion.update!(status: :accepted)
    ApplyKbSuggestionJob.perform_later(@suggestion.id)
    redirect_to edit_business_path(current_business), notice: t("kb_suggestions.accepted")
  end

  # POST /kb_suggestions/:id/reject
  def reject
    @suggestion.update!(status: :rejected)
    redirect_to edit_business_path(current_business), notice: t("kb_suggestions.rejected")
  end

  private

  def set_suggestion
    @suggestion = current_business.kb_suggestions.where(status: [:pending, :expired]).find(params[:id])
  end
end
