class ReadingListItemsController < ApplicationController
  SAVED_JOBS_LIMIT = 30

  def index
    @reading_list_items_index = true
    set_view
    # Saved jobs share the Reading List with saved posts (newest first; archived ones are past)
    @saved_jobs = if current_user
                    JobPost.where(status: %w[published expired archived])
                      .joins(:saved_jobs).where(saved_jobs: { user_id: current_user.id })
                      .order("saved_jobs.created_at DESC").limit(SAVED_JOBS_LIMIT).includes(:updates)
                  else
                    JobPost.none
                  end

    # The app and browsers revalidate this page often: answer 304 when nothing changed (saved posts, saved jobs,
    # the view, the deploy). Signed-in pages stay private, so this is per person.
    return unless current_user

    fresh_when(etag: [current_user.id, current_user.last_reacted_at, current_user.saved_jobs.maximum(:updated_at),
                      @saved_jobs.maximum(:updated_at), @view, I18n.locale, ForemInstance.deployed_at])
  end

  def update
    @reaction = Reaction.find(params[:id])
    not_authorized if @reaction.user_id != session_current_user_id

    @reaction.status = params[:current_status] == "archived" ? "valid" : "archived"
    @reaction.save
    @reaction.user.touch(:last_reacted_at)

    head :ok
  end

  private

  def set_view
    @view = if params[:view] == "archive"
              "archived"
            else
              "valid,confirmed"
            end
  end
end
