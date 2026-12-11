class ReadingListItemsController < ApplicationController
  SAVED_LIMIT = 30
  TABS = %w[posts jobs mock_tests].freeze

  # Bookmarks in three tabs: posts (the reading list app), jobs and mock tests. Saved jobs show their live status,
  # the ones closing soonest first, so a bookmark stays useful without notifications.
  def index
    @reading_list_items_index = true
    set_view
    @tab = params[:tab].presence_in(TABS) || "posts"
    saved_jobs = saved_jobs_scope
    saved_tests = saved_mock_exams_scope
    @saved_jobs_count = saved_jobs.count
    @saved_mock_exams_count = saved_tests.count
    if @tab == "jobs"
      @saved_jobs = saved_jobs.includes(:updates).to_a.sort_by { |job_post| saved_job_order(job_post) }
    elsif @tab == "mock_tests"
      @saved_mock_exams = saved_tests.includes(:tag, :mock_exam_template_stat).to_a
      ids = @saved_mock_exams.map(&:id)
      @hindi_template_ids = MockExamTemplate.hindi_ids(ids)
      @published_counts = MockExamTemplate.published_set_counts(ids)
    end

    # The app and browsers revalidate this page often: answer 304 when nothing changed (saved posts, jobs and
    # tests, the tab and view, the deploy). Signed-in pages stay private, so this is per person.
    return unless current_user

    fresh_when(etag: [current_user.id, current_user.last_reacted_at, current_user.saved_jobs.maximum(:updated_at),
                      saved_jobs.maximum(:updated_at), current_user.saved_mock_exams.maximum(:updated_at),
                      @saved_mock_exams_count, @tab, @view, I18n.locale, ForemInstance.deployed_at])
  end

  def update
    not_authorized if session_current_user_id.blank?

    @reaction = Reaction.readinglist.only_articles.where(user_id: session_current_user_id).find(params[:id])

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

  # Saved jobs that are (or were) public, newest saves first (archived ones are past)
  def saved_jobs_scope
    return JobPost.none unless current_user

    JobPost.where(status: %w[published expired archived])
      .joins(:saved_jobs).where(saved_jobs: { user_id: current_user.id })
      .order("saved_jobs.created_at DESC").limit(SAVED_LIMIT)
  end

  def saved_mock_exams_scope
    return MockExamTemplate.none unless current_user

    MockExamTemplate.active_published
      .joins(:saved_mock_exams).where(saved_mock_exams: { user_id: current_user.id })
      .order("saved_mock_exams.created_at DESC").limit(SAVED_LIMIT)
  end

  # Open online forms by last date, then other open posts (latest change first), then closed ones
  def saved_job_order(job_post)
    return [2, 0] if job_post.closed?
    return [0, job_post.deadline_at.to_i] if job_post.online_form? && job_post.deadline_at

    [1, -job_post.updated_at.to_i]
  end
end
