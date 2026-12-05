# The mock tests list: tabs (for you = followed tags, all, attempted, in progress) and filters, shared by the web page
# (MockExamsController#index) and the Android app's native list (Api::App::MockExamsController), so both always show
# the same tests.
module MockExamsListing
  extend ActiveSupport::Concern

  PER_PAGE = 20
  TABS = %w[for_you all attempted in_progress].freeze

  private

  def load_listing
    @filters = params.slice(:tab, :tag, :difficulty, :fresh).permit(:tab, :tag, :difficulty, :fresh).to_h.symbolize_keys.compact_blank
    base = MockExamTemplate.active_published.for_subforem(RequestStore.store[:subforem])
    @followed_tag_names = current_user ? current_user.cached_followed_tag_names : []
    mine = current_user ? current_user.mock_exam_attempts : MockExamAttempt.none
    @running = mine.in_progress.where("expires_at > ?", Time.current).includes(:mock_exam_template)
      .order(created_at: :desc).to_a
    @bests = mine.submitted_or_timed_out
      .select("DISTINCT ON (mock_exam_template_id) mock_exam_attempts.*")
      .order(Arel.sql("mock_exam_template_id, total_score DESC NULLS LAST"))
      .index_by(&:mock_exam_template_id)

    # Tests sharing any tag with the ones the person follows
    for_you = base.tagged_with_any(@followed_tag_names)
    @tab_counts = {
      "for_you" => @followed_tag_names.any? ? for_you.count : 0,
      "all" => base.count,
      "attempted" => @bests.size,
      "in_progress" => @running.size
    }
    @tab = @filters[:tab].presence_in(TABS) || (@tab_counts["for_you"].positive? ? "for_you" : "all")

    scope = case @tab
            when "for_you" then for_you
            when "attempted" then base.where(id: @bests.keys)
            when "in_progress" then base.where(id: @running.map(&:mock_exam_template_id))
            else base
            end
    scope = scope.tagged_with_any(@filters[:tag]) if @filters[:tag]
    scope = scope.where(difficulty_level: @filters[:difficulty]) if MockExamTemplate.difficulty_levels.key?(@filters[:difficulty])
    scope = scope.where.not(id: @bests.keys) if @filters[:fresh] && @bests.any?
    @templates = scope.includes(:tag, :mock_exam_template_stat).order(created_at: :desc).page(params[:page]).per(PER_PAGE)

    @published_counts = MockExamQuestion
                          .where(mock_exam_template_id: @templates.map(&:id), mock_exam_attempt_id: nil, set_published: true)
                          .where.not(pool_set: nil)
                          .group(:mock_exam_template_id)
                          .distinct.count(:pool_set)
    @filter_tags = Tag.where(name: base.pluck(:tags_array).flatten.uniq).order(:name)
    @filter_tag = @filters[:tag] && Tag.find_by(name: @filters[:tag])
    @hindi_template_ids = MockExamTemplate.hindi_ids(@templates.map(&:id))
    @saved_template_ids = saved_template_ids(@templates.map(&:id))
    @mock_alerts_on = mock_alerts_on?
    @attempts_left = premium_attempts_remaining
  end

  def saved_template_ids(template_ids)
    return Set.new unless current_user

    current_user.saved_mock_exams.where(mock_exam_template_id: template_ids).pluck(:mock_exam_template_id).to_set
  end

  def mock_alerts_on?
    current_user&.notification_setting&.mobile_mock_exam_notifications || false
  end

  def premium_attempts_remaining
    return nil unless current_user
    policy = MockExamAttemptPolicy.new(current_user, MockExamAttempt)
    policy.daily_attempts_remaining
  end

  def premium_upgrade_url
    return nil if current_user&.cached_base_subscriber?

    "/subscriptions/new"
  end
end
