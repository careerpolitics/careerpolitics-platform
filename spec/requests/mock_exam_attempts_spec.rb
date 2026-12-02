require "rails_helper"

RSpec.describe "Mock exam attempts", type: :request do
  let(:user) { create(:user) }
  let(:template) { create(:mock_exam_template, total_questions: 4, duration_minutes: 30) }
  let!(:questions) do
    %w[General\ Knowledge General\ Knowledge Current\ Affairs Current\ Affairs].each_with_index.map do |section, i|
      create(:mock_exam_question, mock_exam_template: template, section_name: section, position: i + 1,
                                  pool_set: 1, set_published: true, correct_option_key: "A")
    end
  end
  let(:json) { { "Accept" => "application/json" } }

  before do
    sign_in user
    allow(MockExams::RefreshTemplateStatsWorker).to receive(:perform_async)
  end

  def start
    post "/mock_exams/#{template.slug}/attempts", headers: json
    MockExamAttempt.find(response.parsed_body["id"])
  end

  def answer(attempt, question, key)
    post mock_exam_responses_path, headers: json, params: {
      mock_exam_attempt_id: attempt.id, mock_exam_question_id: question.id,
      mock_exam_response: { selected_option_key: key }
    }
  end

  it "starts an attempt for any signed-in user, using the bank questions without copies" do
    expect { start }.not_to change(MockExamQuestion, :count)

    attempt = MockExamAttempt.last
    expect(attempt.mock_exam_responses.order(:position).pluck(:mock_exam_question_id)).to eq(questions.map(&:id))
    expect(attempt).to be_ranked
  end

  it "resumes the attempt in progress instead of starting another" do
    first = start

    post "/mock_exams/#{template.slug}/attempts", headers: json

    expect(response.parsed_body).to include("id" => first.id, "resumed" => true)
    expect(user.mock_exam_attempts.count).to eq(1)
  end

  it "shows unopened questions as not visited, and marks a question visited once saved" do
    attempt = start

    get "/mock_exams/#{template.slug}/attempts/#{attempt.id}.json"
    expect(response.parsed_body["responses"].values.pluck("visited")).to all(be(false))

    answer(attempt, questions.first, "A")
    expect(response.parsed_body["visited"]).to be(true)
  end

  it "rejects answers after the time is up and submits late attempts as timed out" do
    attempt = start

    travel_to(33.minutes.from_now) do
      answer(attempt, questions.first, "A")
      expect(response).to have_http_status(:gone)

      patch "/mock_exams/#{template.slug}/attempts/#{attempt.id}/submit", headers: json
      expect(attempt.reload).to be_timed_out
      expect(attempt.submitted_at).to be_within(1.second).of(attempt.expires_at)
    end
  end

  it "accepts an answer just after the end (grace period)" do
    attempt = start

    travel_to(31.minutes.from_now) do
      answer(attempt, questions.first, "A")
      expect(response).to have_http_status(:ok)
    end
  end

  it "scores a submit, counting accuracy over answered questions" do
    attempt = start
    answer(attempt, questions[0], "A")
    answer(attempt, questions[1], "B")

    patch "/mock_exams/#{template.slug}/attempts/#{attempt.id}/submit", headers: json,
                                                                       params: { time_per_question: { questions[0].id => 99_999 } }

    attempt.reload
    expect(attempt).to be_submitted
    expect(attempt.correct_count).to eq(1)
    expect(attempt.accuracy_percent).to eq(50.0)
    expect(attempt.time_per_question[questions[0].id.to_s]).to eq(30.minutes.to_i) # capped
  end

  it "doesn't show the answers before the attempt is over" do
    attempt = start

    get "/mock_exams/#{template.slug}/attempts/#{attempt.id}/results.json"

    expect(response).to have_http_status(:forbidden)
    expect(response.body).not_to include("correct_option_key")
  end

  it "scores a double submit once" do
    attempt = start
    answer(attempt, questions[0], "A")
    allow(MockExams::ScoringService).to receive(:new).and_call_original

    2.times { patch "/mock_exams/#{template.slug}/attempts/#{attempt.id}/submit", headers: json }

    expect(MockExams::ScoringService).to have_received(:new).once
  end

  it "doesn't close a test on reload while answers sent in the grace period may still arrive" do
    attempt = start

    travel_to(31.minutes.from_now) do
      get "/mock_exams/#{template.slug}/attempts/#{attempt.id}.json"
      expect(attempt.reload).to be_in_progress
      answer(attempt, questions.first, "A")
      expect(response).to have_http_status(:ok)
    end
  end

    it "doesn't rank a retake of the same set" do
    first = start
    patch "/mock_exams/#{template.slug}/attempts/#{first.id}/submit", headers: json

    second = start

    expect(second).not_to eq(first)
    expect(second).not_to be_ranked
  end

  it "keeps a question that has been answered when an admin tries to delete it" do
    start
    expect(questions.first.destroy).to be(false)
    expect(MockExamQuestion.exists?(questions.first.id)).to be(true)
  end

  context "with timed sections" do
    let(:template) { create(:mock_exam_template, :sectional, total_questions: 4) }

    it "accepts answers in the current section only and moves on with next_section" do
      attempt = start
      expect(attempt.section_ends_at).to be_within(5.seconds).of(10.minutes.from_now)

      answer(attempt, questions[2], "A")
      expect(response).to have_http_status(:gone)

      patch "/mock_exams/#{template.slug}/attempts/#{attempt.id}/next_section", headers: json, params: { from: 0 }
      expect(response.parsed_body["section_index"]).to eq(1)

      # A repeated request doesn't skip another section
      patch "/mock_exams/#{template.slug}/attempts/#{attempt.id}/next_section", headers: json, params: { from: 0 }
      expect(response.parsed_body["section_index"]).to eq(1)

      answer(attempt, questions[2], "A")
      expect(response).to have_http_status(:ok)
    end
  end
end
