class MockExamsController < ApplicationController
  PER_PAGE = 20
  TABS = %w[for_you all attempted in_progress].freeze

  # Signed-out pages are the same for everyone (edge-cached); signed in, they show the person's progress
  before_action :set_cache_control_headers, only: %i[index show], unless: -> { request.format.json? || user_signed_in? }
  # The list and the test pages are public (search engines too); starting a test needs an account
  before_action :authenticate_user!, only: %i[dashboard sets leaderboard stats save]
  before_action :set_template_by_slug, only: %i[show leaderboard stats sets save]

  rescue_from ActiveRecord::RecordNotFound do
    render file: Rails.public_path.join("404.html"), layout: false, status: :not_found
  end

  def index
    respond_to do |format|
      format.html { load_listing }
      format.json do
        @mock_exam_templates = MockExamTemplate
                                 .active_published
                                 .for_subforem(RequestStore.store[:subforem])
                                 .includes(:mock_exam_template_stat, :tag)
                                 .order(created_at: :desc)
        followed = if current_user
                     current_user.follows.where(followable_type: "ActsAsTaggableOn::Tag")
                                 .includes(:followable)
                                 .filter_map { |f| f.followable ? { id: f.followable.id, name: f.followable.name } : nil }
                   else
                     []
                   end
        template_ids = @mock_exam_templates.map(&:id)
        @published_counts = MockExamQuestion
                              .where(mock_exam_template_id: template_ids, mock_exam_attempt_id: nil, set_published: true)
                              .where.not(pool_set: nil)
                              .group(:mock_exam_template_id)
                              .distinct.count(:pool_set)
        render json: {
          templates: @mock_exam_templates.map { |t| template_json(t) },
          followed_tags: followed,
          user_signed_in: current_user.present?,
          is_premium: current_user&.cached_base_subscriber? || false,
          trial_attempts_remaining: premium_attempts_remaining,
          upgrade_url: premium_upgrade_url,
        }
      end
    end
  end

  def show
    @stats = @template.mock_exam_template_stat

    respond_to do |format|
      format.html { load_test_page }
      format.json do
        render json: template_json(@template).merge(
          stats: @stats ? stats_json(@stats) : nil,
          pool_ready: @template.pool_ready?,
          can_attempt: can_attempt?,
          user_signed_in: current_user.present?,
          is_premium: current_user&.cached_base_subscriber? || false,
          trial_attempts_remaining: premium_attempts_remaining,
          upgrade_url: premium_upgrade_url,
          )
      end
    end
  end

  def leaderboard
    entries = build_leaderboard_entries
    render json: { entries: entries }
  end

  def sets
    render json: { sets: build_sets_data }
  end

  def stats
    stat = @template.mock_exam_template_stat
    render json: stat ? full_stats_json(stat) : { error: "No stats available" }
  end


  def dashboard
    attempts = current_user.mock_exam_attempts
                           .submitted_or_timed_out
                           .includes(:mock_exam_template)
                           .order(submitted_at: :desc)
                           .limit(50)

    completed = attempts.count
    scores = attempts.pluck(:accuracy_percent).compact

    respond_to do |format|
      format.html
      format.json do
        policy = MockExamAttemptPolicy.new(current_user, MockExamAttempt)
        render json: {
          total_attempts: current_user.mock_exam_attempts.count,
          completed_attempts: completed,
          best_score: scores.max,
          avg_accuracy: scores.any? ? (scores.sum / scores.size).round(1) : nil,
          streak_days: calculate_streak,
          trend: attempts.first(20).reverse.map do |a|
            { accuracy_percent: a.accuracy_percent, date: a.submitted_at&.to_date }
          end,
          section_accuracy: build_section_accuracy(attempts),
          attempts: attempts.map { |a| dashboard_attempt_json(a) },
          is_premium: current_user.cached_base_subscriber?,
          trial_attempts_remaining: policy.daily_attempts_remaining,
          upgrade_url: new_subscription_path
        }
      end
    end
  end

  # Bookmark / remove the bookmark (toggle): the Reading List's "Mock tests" tab. A bookmark only, no notifications.
  # Plain form post, so it works without JavaScript; JSON for scripts.
  def save
    saved = current_user.saved_mock_exams.find_by(mock_exam_template: @template)
    begin
      saved ? saved.destroy : current_user.saved_mock_exams.create!(mock_exam_template: @template)
    rescue ActiveRecord::RecordNotUnique
      # A double tap saved it a moment ago
    end

    respond_to do |format|
      format.html { redirect_back fallback_location: mock_exam_path(@template.slug) }
      format.json { render json: { saved: saved.nil? } }
    end
  end

  private

  def build_sets_data
    published = @template.published_sets
    set_numbers = published.keys

    attempts_by_set = @template.mock_exam_attempts
                               .where(pool_set: set_numbers)
                               .group(:pool_set).count

    user_bests = if current_user
                   current_user.mock_exam_attempts
                               .for_template(@template)
                               .submitted_or_timed_out
                               .where(pool_set: set_numbers)
                               .order(Arel.sql("total_score DESC NULLS LAST"), submitted_at: :asc)
                               .group_by(&:pool_set)
                               .transform_values(&:first)
                 else
                   {}
                 end

    difficulties_by_set = @template.pool_questions
                                   .where(pool_set: set_numbers, set_published: true)
                                   .group(:pool_set, :difficulty).count

    labels_by_set = @template.pool_questions
                             .where(pool_set: set_numbers)
                             .group(:pool_set)
                             .minimum(:created_at)

    sets_data = published.map do |set_number, count|
      best_attempt = user_bests[set_number]
      user_attempt_data = if best_attempt
                            {
                              attempt_id: best_attempt.id,
                              total_score: best_attempt.total_score,
                              max_possible_score: best_attempt.max_possible_score,
                              accuracy_percent: best_attempt.accuracy_percent,
                              percentile: best_attempt.percentile,
                            }
                          end

      set_difficulties = difficulties_by_set.each_with_object({}) do |((ps, diff), cnt), h|
        h[diff] = cnt if ps == set_number
      end
      primary_difficulty = set_difficulties.max_by { |_, v| v }&.first || "mixed"

      set_date = labels_by_set[set_number]
      label = if set_date
                "#{set_date.strftime("%d-%m")}-#{Digest::MD5.hexdigest("#{@template.id}-#{set_number}")[0, 3]}"
              else
                "Set #{set_number}"
              end

      {
        set_number: set_number,
        label: label,
        question_count: count,
        attempts_count: attempts_by_set[set_number] || 0,
        user_attempted: best_attempt.present?,
        user_attempt_data: user_attempt_data,
        difficulty: primary_difficulty,
        difficulty_breakdown: set_difficulties
      }
    end
    sets_data
  end

  # The list: tabs (for you = followed tags, all, attempted, in progress) and filters, all in the URL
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
    @jobs_by_template = open_jobs_for(@templates)
    @hindi_template_ids = MockExamTemplate.hindi_ids(@templates.map(&:id))
    @saved_template_ids = saved_template_ids(@templates.map(&:id))
    @mock_alerts_on = mock_alerts_on?
    @attempts_left = premium_attempts_remaining
  end

  # The next open recruitment for each test (the next to close among the jobs sharing any of its tags): the exam's
  # status chip on its card
  def open_jobs_for(templates)
    tag_names = templates.flat_map(&:tag_names).uniq
    return {} if tag_names.empty?

    jobs = JobPost.available.tagged_with_any(tag_names)
      .reorder(Arel.sql("job_posts.deadline_at ASC NULLS LAST"), published_at: :desc)
      .limit(100).includes(:updates).to_a
    templates.to_h { |template| [template.id, jobs.find { |job| job.tag_names.intersect?(template.tag_names) }] }.compact
  end

  def saved_template_ids(template_ids)
    return Set.new unless current_user

    current_user.saved_mock_exams.where(mock_exam_template_id: template_ids).pluck(:mock_exam_template_id).to_set
  end

  def mock_alerts_on?
    current_user&.notification_setting&.mobile_mock_exam_notifications || false
  end

  # The public test page; signed in, with the person's sets, scores and a running attempt
  def load_test_page
    @running = current_user&.mock_exam_attempts&.in_progress&.for_template(@template)
      &.where("expires_at > ?", Time.current)&.order(created_at: :desc)&.first
    @sets = build_sets_data
    @leaders = build_leaderboard_entries(limit: 5)
    @related_jobs = @template.related_job_posts.to_a
    @saved_job_ids = if current_user && @related_jobs.any?
                       current_user.saved_jobs.where(job_post_id: @related_jobs.map(&:id)).pluck(:job_post_id).to_set
                     else
                       Set.new
                     end
    @can_attempt = can_attempt?
    @attempts_left = premium_attempts_remaining
    @saved = current_user ? current_user.saved_mock_exams.exists?(mock_exam_template: @template) : false
    @mock_alerts_on = mock_alerts_on?
    @hindi = MockExamTemplate.hindi_ids([@template.id]).include?(@template.id)
    # "Last updated": when the newest published set was added
    @updated_on = @template.pool_questions.where(set_published: true).maximum(:created_at)&.to_date
  end

  def template_json(template)
    {
      id: template.id,
      title: template.title,
      slug: template.slug,
      description: template.description,
      total_questions: template.total_questions,
      duration_minutes: template.duration_minutes,
      marks_per_correct: template.marks_per_correct,
      negative_marks_per_wrong: template.negative_marks_per_wrong,
      difficulty_level: template.difficulty_level,
      sections_config: template.sections_config,
      has_calculator: template.has_calculator,
      has_scratchpad: template.has_scratchpad,
      published_sets_count: @published_counts ? (@published_counts[template.id] || 0) : template.published_set_count,
      tag_list: template.tag ? [{ name: template.tag.name, id: template.tag.id, bg_color_hex: template.tag.bg_color_hex }] : [],
      # All its tags, the primary first
      tag_names: template.tag_names
    }
  end

  # A URL an admin changed on purpose redirects (301) to the current one
  def set_template_by_slug
    @template = MockExamTemplate.includes(:tag).find_by(slug: params[:slug], active: true, published: true)
    return if @template

    moved = MockExamTemplate.active_published.find_by_previous_slug(params[:slug])
    raise ActiveRecord::RecordNotFound unless moved && action_name == "show"

    redirect_to mock_exam_path(moved.slug), status: :moved_permanently
  end

  def stats_json(stats)
    return unless stats&.sufficient_data?

    {
      total_attempts: stats.total_attempts,
      unique_users: stats.unique_users,
      average_score: stats.average_score,
      median_score: stats.median_score,
      highest_score: stats.highest_score,
      average_accuracy: stats.average_accuracy,
      average_time_seconds: stats.average_time_seconds,
      score_distribution: stats.score_distribution,
      completion_rate: stats.completion_rate
    }
  end

  def full_stats_json(stats)
    base = stats_json(stats) || {}
    base.merge(
      section_averages: stats.section_averages,
      difficulty_accuracy: stats.difficulty_accuracy,
      last_refreshed_at: stats.last_refreshed_at,
      )
  end

  # First attempts only (a retake already knows the answers); one entry per person and set
  def build_leaderboard_entries(limit: 20)
    scope = @template.mock_exam_attempts.submitted_or_timed_out.ranked

    case params[:filter]
    when "week"
      scope = scope.where("submitted_at >= ?", 1.week.ago)
    when "month"
      scope = scope.where("submitted_at >= ?", 1.month.ago)
    end

    scope = scope.where(pool_set: params[:set]) if params[:set].present?

    # One per person and set, chosen in the database (a subquery, not every id loaded into Ruby)
    best_attempts = scope
                      .select("DISTINCT ON (user_id, pool_set) id")
                      .order(Arel.sql("user_id, pool_set, total_score DESC NULLS LAST, " \
                                        "EXTRACT(EPOCH FROM (submitted_at - started_at)) ASC NULLS LAST, " \
                                        "submitted_at ASC"))

    attempts = MockExamAttempt
                 .where(id: best_attempts)
                 .order(total_score: :desc)
                 .order(Arel.sql("EXTRACT(EPOCH FROM (submitted_at - started_at)) ASC NULLS LAST"))
                 .order(submitted_at: :asc)
                 .limit(limit)
                 .includes(:user)
                 .to_a
    labels = @template.set_labels(attempts.map(&:pool_set))

    attempts.map do |attempt|
      {
        attempt_id: attempt.id,
        user_id: attempt.user_id,
        username: attempt.user.username,
        name: attempt.user.name.presence || attempt.user.username,
        profile_image: attempt.user.profile_image_90,
        total_score: attempt.total_score,
        max_possible_score: attempt.max_possible_score,
        accuracy_percent: attempt.accuracy_percent,
        pool_set: attempt.pool_set,
        set_label: labels[attempt.pool_set],
        time_taken_seconds: if attempt.submitted_at && attempt.started_at
                              (attempt.submitted_at - attempt.started_at).to_i
                            end
      }
    end
  end

  def dashboard_attempt_json(attempt)
    {
      id: attempt.id,
      template_title: attempt.mock_exam_template.title,
      template_slug: attempt.mock_exam_template.slug,
      total_score: attempt.total_score,
      max_possible_score: attempt.max_possible_score,
      accuracy_percent: attempt.accuracy_percent,
      percentile: attempt.percentile,
      submitted_at: attempt.submitted_at
    }
  end

  def build_section_accuracy(attempts)
    section_data = {}
    attempts.pluck(:section_scores).compact.each do |scores|
      scores.each do |name, data|
        section_data[name] ||= { correct: 0, total: 0 }
        # Accuracy of the questions answered, as in the results (scoring stores "incorrect")
        section_data[name][:correct] += data["correct"] || 0
        section_data[name][:total] += (data["correct"] || 0) + (data["incorrect"] || 0)
      end
    end

    section_data.transform_values do |d|
      d[:total].positive? ? (d[:correct].to_f / d[:total] * 100).round(1) : 0
    end
  end

  # Days in a row with a finished test, up to today (or yesterday, if none today yet)
  def calculate_streak
    dates = current_user.mock_exam_attempts
                        .where("submitted_at >= ?", 90.days.ago)
                        .where.not(submitted_at: nil)
                        .pluck(Arel.sql("DISTINCT DATE(submitted_at)"))
                        .to_set
    day = dates.include?(Date.current) ? Date.current : Date.current - 1.day
    streak = 0
    while dates.include?(day)
      streak += 1
      day -= 1.day
    end
    streak
  end

  def can_attempt?
    return false unless current_user
    policy = MockExamAttemptPolicy.new(current_user, MockExamAttempt)
    policy.create?
  rescue Pundit::NotAuthorizedError
    false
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
