require "rails_helper"

RSpec.describe MockExamAttempt, type: :model do
  describe "validations" do
    it { is_expected.to validate_presence_of(:started_at) }
    it { is_expected.to validate_presence_of(:expires_at) }
  end

  describe "associations" do
    it { is_expected.to belong_to(:mock_exam_template) }
    it { is_expected.to belong_to(:user) }
    it { is_expected.to have_many(:mock_exam_responses).dependent(:destroy) }
    it { is_expected.to have_many(:mock_exam_questions).through(:mock_exam_responses) }
    it { is_expected.to have_many(:copied_questions).dependent(:destroy) }
  end

  describe "timed sections" do
    let(:template) { create(:mock_exam_template, :sectional) }
    let(:attempt) do
      create(:mock_exam_attempt, mock_exam_template: template, started_at: Time.current,
                                 expires_at: 30.minutes.from_now, section_ends_at: 10.minutes.from_now)
    end
    let(:first_section_question) { create(:mock_exam_question, mock_exam_template: template, section_name: "General Knowledge") }
    let(:second_section_question) { create(:mock_exam_question, mock_exam_template: template, section_name: "Current Affairs") }

    it "accepts answers only in the current section" do
      expect(attempt.accepting_answer_for?(first_section_question)).to be(true)
      expect(attempt.accepting_answer_for?(second_section_question)).to be(false)
    end

    it "accepts the closed section's answers within the grace period only" do
      travel_to(11.minutes.from_now) do
        attempt.sync_section!
        expect(attempt.accepting_answer_for?(first_section_question)).to be(true) # sent in the last seconds
      end
    end

    it "moves to the next section when its time is up" do
      travel_to(13.minutes.from_now) do
        attempt.sync_section!
        expect(attempt.section_index).to eq(1)
        expect(attempt.accepting_answer_for?(second_section_question)).to be(true)
        expect(attempt.accepting_answer_for?(first_section_question)).to be(false)
      end
    end

    it "lets the person finish a section early" do
      attempt.advance_section!
      expect(attempt.section_index).to eq(1)
      expect(attempt.section_ends_at).to be_within(5.seconds).of(20.minutes.from_now)
    end

    it "ends after the last section" do
      attempt.advance_section!
      travel_to(21.minutes.from_now) { expect(attempt).to be_expired }
    end
  end

  describe "#close_if_expired!" do
    it "scores an attempt whose time ran out" do
      allow(MockExams::RefreshTemplateStatsWorker).to receive(:perform_async)
      attempt = create(:mock_exam_attempt, started_at: 40.minutes.ago, expires_at: 10.minutes.ago)

      expect(attempt.close_if_expired!).to be(true)
      expect(attempt.reload).to be_timed_out
      expect(attempt.submitted_at).to be_within(1.second).of(attempt.expires_at)
    end

    it "leaves a running attempt alone" do
      attempt = create(:mock_exam_attempt)

      expect(attempt.close_if_expired!).to be(false)
      expect(attempt.reload).to be_in_progress
    end
  end

  describe "#expired?" do
    it "returns true when expires_at is in the past" do
      attempt = build(:mock_exam_attempt, expires_at: 1.minute.ago)
      expect(attempt.expired?).to be(true)
    end

    it "returns false when expires_at is in the future" do
      attempt = build(:mock_exam_attempt, expires_at: 30.minutes.from_now)
      expect(attempt.expired?).to be(false)
    end
  end

  describe "#time_remaining_seconds" do
    it "returns positive seconds when time is left" do
      attempt = build(:mock_exam_attempt, expires_at: 10.minutes.from_now)
      expect(attempt.time_remaining_seconds).to be_between(590, 600)
    end

    it "returns 0 when expired" do
      attempt = build(:mock_exam_attempt, expires_at: 1.minute.ago)
      expect(attempt.time_remaining_seconds).to eq(0)
    end

    it "returns 0 when submitted" do
      attempt = build(:mock_exam_attempt, :submitted, expires_at: 10.minutes.from_now)
      expect(attempt.time_remaining_seconds).to eq(0)
    end
  end

  describe "database rules" do
    let(:user) { create(:user) }
    let(:template) { create(:mock_exam_template) }

    it "allows one running attempt per person and test" do
      create(:mock_exam_attempt, user: user, mock_exam_template: template)

      expect { create(:mock_exam_attempt, user: user, mock_exam_template: template) }
        .to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "allows one ranked attempt per person and set" do
      create(:mock_exam_attempt, :submitted, user: user, mock_exam_template: template, pool_set: 1)

      expect { create(:mock_exam_attempt, :submitted, user: user, mock_exam_template: template, pool_set: 1) }
        .to raise_error(ActiveRecord::RecordNotUnique)
    end
  end
end
