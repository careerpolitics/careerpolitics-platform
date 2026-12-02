class MockExamAttemptsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_template
  before_action :set_attempt, only: %i[show submit results next_section]

  def create
    # One attempt at a time per test: an attempt still running is resumed (on any device)
    if (running = resumable_attempt)
      redirect_to_attempt(running, resumed: true)
      return
    end

    unless policy(MockExamAttempt).create?
      msg = mock_exam_access_denied_message
      respond_to do |format|
        format.html { redirect_to mock_exam_path(slug: @template.slug), alert: msg }
        format.json do
          render json: {
            error: "mock_exam_access_required",
            message: msg,
            is_premium: current_user.cached_base_subscriber?,
            upgrade_url: new_subscription_path,
          }, status: :forbidden
        end
      end
      return
    end
    authorize MockExamAttempt

    selected_set = params[:pool_set].present? ? params[:pool_set].to_i : nil
    service = MockExams::AssembleExamService.new(@template, current_user, pool_set: selected_set)
    questions = service.call

    unless questions
      msg = "No published questions available. Please try a different set or try later."
      respond_to do |format|
        format.html { redirect_to mock_exam_path(slug: @template.slug), alert: msg }
        format.json { render json: { errors: [msg] }, status: :unprocessable_entity }
      end
      return
    end

    pool_set = service.pool_set || selected_set
    now = Time.current
    first_section = @template.section_durations.first if @template.sectional_timing?
    @attempt = current_user.mock_exam_attempts.build(
      mock_exam_template: @template,
      started_at: now,
      expires_at: now + @template.total_duration,
      section_index: 0,
      section_ends_at: first_section && (now + first_section),
      pool_set: pool_set,
      # The first attempt of a set counts for the leaderboard; retakes don't
      ranked: !current_user.mock_exam_attempts.for_template(@template).exists?(pool_set: pool_set),
    )
    authorize @attempt

    saved = save_attempt(questions)
    if saved == :running
      # A double tap: the first request started the attempt a moment ago
      redirect_to_attempt(resumable_attempt || @attempt, resumed: true)
      return
    end

    unless saved
      respond_to do |format|
        format.html { redirect_to mock_exam_path(slug: @template.slug), alert: @attempt.errors.full_messages.first }
        format.json { render json: { errors: @attempt.errors.full_messages }, status: :unprocessable_entity }
      end
      return
    end

    redirect_to_attempt(@attempt)
  end

  def show
    authorize @attempt

    @attempt.close_if_expired!(grace: true)
    @attempt.sync_section!

    unless @attempt.in_progress?
      results_path = results_mock_exam_attempt_path(mock_exam_slug: @template.slug, id: @attempt.id)
      respond_to do |format|
        format.html { redirect_to results_path }
        format.json { render json: { status: @attempt.status, redirect_to: results_path } }
      end
      return
    end

    # Never from the browser's cache: back from the result must not show the finished test again
    response.headers["Cache-Control"] = "no-store"
    respond_to do |format|
      format.html
      format.json do
        render json: attempt_json(@attempt)
      end
    end
  end

  def submit
    authorize @attempt

    unless @attempt.in_progress?
      respond_to do |format|
        format.html { redirect_to results_mock_exam_attempt_path(mock_exam_slug: @template.slug, id: @attempt.id) }
        format.json { render json: { redirect_to: results_mock_exam_attempt_path(mock_exam_slug: @template.slug, id: @attempt.id) } }
      end
      return
    end

    time_per_question = sanitized_time_per_question
    # Locked: a double tap (or a submit racing the time-out job) scores it once
    finished = MockExamAttempt.transaction do
      @attempt.lock!
      next false unless @attempt.in_progress?

      @attempt.sync_section!
      @attempt.time_per_question = time_per_question if time_per_question.present?
      # The server's clock decides: a submit after the time (plus the grace period) counts as timed out, at the end
      late = @attempt.expired? && Time.current > @attempt.deadline + MockExamAttempt::ANSWER_GRACE
      @attempt.status = late ? :timed_out : :submitted
      @attempt.submitted_at = late ? @attempt.deadline : Time.current
      @attempt.save!
      true
    end
    MockExams::ScoringService.new(@attempt).call if finished

    respond_to do |format|
      format.html { redirect_to results_mock_exam_attempt_path(mock_exam_slug: @template.slug, id: @attempt.id) }
      format.json { render json: { redirect_to: results_mock_exam_attempt_path(mock_exam_slug: @template.slug, id: @attempt.id) } }
    end
  end

  # Timed sections: the person finishes the current section early ([from] = the section the page is on, so a
  # repeated request doesn't skip a section). Returns the attempt as for show.
  def next_section
    authorize @attempt, :submit?

    @attempt.sync_section!
    @attempt.advance_section! if params[:from].to_i == @attempt.section_index
    render json: attempt_json(@attempt)
  end

  def results
    authorize @attempt

    # The answers and solutions only once the attempt is over (otherwise they could be read mid-test)
    @attempt.close_if_expired!(grace: true)
    if @attempt.in_progress?
      attempt_path = mock_exam_attempt_path(mock_exam_slug: @template.slug, id: @attempt.id)
      respond_to do |format|
        format.html { redirect_to attempt_path }
        format.json { render json: { error: "attempt_in_progress", redirect_to: attempt_path }, status: :forbidden }
      end
      return
    end

    respond_to do |format|
      format.html
      format.json do
        render json: results_json(@attempt)
      end
    end
  end

  private

  def mock_exam_access_denied_message
    "You've used today's 2 free tests. CP++ members can take unlimited tests."
  end

  # Saves the attempt with its responses. The database allows one running attempt per test and one ranked attempt
  # per set: a parallel first attempt of the same set makes this one a retake; a parallel running one is resumed.
  def save_attempt(questions)
    retried = false
    begin
      MockExamAttempt.transaction do
        next false unless @attempt.save

        # The questions stay in the bank; the responses hold the attempt's order
        rows = questions.map.with_index(1) do |question, position|
          { mock_exam_attempt_id: @attempt.id, mock_exam_question_id: question.id, position: position }
        end
        MockExamResponse.insert_all!(rows)
        true
      end
    rescue ActiveRecord::RecordNotUnique => e
      return :running if e.message.include?("idx_mock_attempts_one_running")
      raise unless e.message.include?("idx_mock_attempts_one_ranked") && !retried

      retried = true
      @attempt = @attempt.dup.tap { |attempt| attempt.ranked = false }
      retry
    end
  end

  def resumable_attempt
    running = current_user.mock_exam_attempts.in_progress.for_template(@template).order(created_at: :desc).first
    running unless running.nil? || running.close_if_expired!(grace: true)
  end

  def redirect_to_attempt(attempt, resumed: false)
    path = mock_exam_attempt_path(mock_exam_slug: @template.slug, id: attempt.id)
    respond_to do |format|
      format.html { redirect_to path }
      format.json { render json: { id: attempt.id, redirect_to: path, resumed: resumed } }
    end
  end

  # Seconds per question from the page: only this attempt's questions, each at most the test's length
  def sanitized_time_per_question
    raw = params[:time_per_question]
    return {} unless raw.respond_to?(:to_unsafe_h)

    limit = @template.total_duration.to_i
    question_ids = @attempt.mock_exam_responses.pluck(:mock_exam_question_id).to_set(&:to_s)
    raw.to_unsafe_h.each_with_object({}) do |(question_id, seconds), times|
      times[question_id.to_s] = seconds.to_i.clamp(0, limit) if question_ids.include?(question_id.to_s)
    end
  end

  def set_template
    @template = MockExamTemplate.find_by!(slug: params[:mock_exam_slug], active: true, published: true)
  end

  def set_attempt
    @attempt = current_user.mock_exam_attempts.find(params[:id])
  end

  def attempt_json(attempt)
    ordered = attempt.ordered_responses
    {
      id: attempt.id,
      status: attempt.status,
      time_remaining_seconds: attempt.time_remaining_seconds,
      # Timed sections: only the current section can be answered; it ends after section_time_remaining_seconds
      sectional: attempt.sectional?,
      section_index: attempt.section_index,
      section_time_remaining_seconds: attempt.section_time_remaining_seconds,
      template: {
        title: @template.title,
        total_questions: @template.total_questions,
        duration_minutes: @template.duration_minutes,
        marks_per_correct: @template.marks_per_correct,
        negative_marks_per_wrong: @template.negative_marks_per_wrong,
        has_calculator: @template.has_calculator,
        has_scratchpad: @template.has_scratchpad,
        sections_config: @template.sections_config,
        question_display_mode: @template.question_display_mode,
      },
      questions: ordered.map { |response| question_json(response.mock_exam_question) },
      responses: ordered.to_h do |response|
        [response.mock_exam_question_id, {
          id: response.id,
          selected_option_key: response.selected_option_key,
          marked_for_review: response.marked_for_review,
          time_spent_seconds: response.time_spent_seconds,
          visited: response.visited_at.present?,
        }]
      end,
    }
  end

  def question_json(question)
    {
      id: question.id,
      position: question.position,
      section_name: question.section_name,
      question_type: question.question_type,
      question_format: question.question_format,
      question_text: question.question_text,
      question_html: question.question_html,
      question_svg: question.question_svg,
      text_hi: question.text_hi,
      options: question.options,
    }
  end

  def results_json(attempt)
    {
      id: attempt.id,
      user_id: attempt.user_id,
      status: attempt.status,
      total_score: attempt.total_score,
      max_possible_score: attempt.max_possible_score,
      correct_count: attempt.correct_count,
      incorrect_count: attempt.incorrect_count,
      unanswered_count: attempt.unanswered_count,
      total_questions: attempt.total_questions,
      accuracy_percent: attempt.accuracy_percent,
      percentile: attempt.percentile,
      rank: attempt.rank,
      avg_time_per_question: attempt.avg_time_per_question,
      section_scores: attempt.section_scores,
      difficulty_breakdown: build_difficulty_breakdown(attempt),
      time_per_question: attempt.time_per_question,
      questions: begin
                   attempt.ordered_responses.map { |response|
                     q = response.mock_exam_question
                     question_json(q).merge(
                       correct_option_key: q.correct_option_key,
                       explanation: q.explanation,
                       explanation_html: q.explanation_html,
                       explanation_hi: q.explanation_hi,
                       solution_steps: q.solution_steps,
                       solution_steps_html: q.solution_steps_html,
                       difficulty: q.difficulty,
                       topic_tags: q.topic_tags,
                       selected_option_key: response.selected_option_key,
                       is_correct: response.is_correct,
                       time_spent_seconds: response.time_spent_seconds,
                       )
                   }
                 end,
    }
  end

  def build_difficulty_breakdown(attempt)
    responses = attempt.mock_exam_responses.includes(:mock_exam_question).where.not(selected_option_key: nil)
    result = {}
    %w[easy medium hard].each do |diff|
      diff_responses = responses.select { |r| r.mock_exam_question.difficulty == diff }
      total = diff_responses.size
      correct = diff_responses.count(&:correct?)
      result[diff] = total.positive? ? (correct.to_f / total * 100).round(1) : 0
    end
    result
  end
end
