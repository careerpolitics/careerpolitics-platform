class MockExamResponsesController < ApplicationController
  before_action :authenticate_user!

  def create
    attempt = current_user.mock_exam_attempts.find(params[:mock_exam_attempt_id])
    authorize attempt, :show?

    question = attempt.mock_exam_questions.find(params[:mock_exam_question_id])
    return time_up(attempt) unless attempt.accepting_answer_for?(question)

    save_response(attempt.mock_exam_responses.find_or_initialize_by(mock_exam_question: question), attempt)
  end

  def update
    response = MockExamResponse.includes(:mock_exam_question, mock_exam_attempt: :mock_exam_template).find(params[:id])
    attempt = response.mock_exam_attempt
    authorize attempt, :show?

    return time_up(attempt) unless attempt.accepting_answer_for?(response.mock_exam_question)

    save_response(response, attempt)
  end

  private

  # Every save (an answer, a mark, or just opening the question) also marks the question as visited
  def save_response(response, attempt)
    response.assign_attributes(response_params)
    response.time_spent_seconds = response.time_spent_seconds.to_i.clamp(0, attempt.mock_exam_template.total_duration.to_i)
    response.visited_at ||= Time.current

    if response.save
      render json: {
        id: response.id,
        selected_option_key: response.selected_option_key,
        marked_for_review: response.marked_for_review,
        time_spent_seconds: response.time_spent_seconds,
        visited: true,
      }
    else
      render json: { errors: response.errors.full_messages }, status: :unprocessable_entity
    end
  end

  # The attempt is over, or (timed sections) the question's section is closed: the page stops retrying
  def time_up(attempt)
    render json: { error: "time_up", status: attempt.status, section_index: attempt.section_index }, status: :gone
  end

  def response_params
    params.require(:mock_exam_response).permit(:selected_option_key, :marked_for_review, :time_spent_seconds)
  end
end
