require "rails_helper"

RSpec.describe MockExams::CloseExpiredAttemptsWorker do
  before { allow(MockExams::RefreshTemplateStatsWorker).to receive(:perform_async) }

  it "times out and scores attempts past their end (plus the grace period)" do
    expired = create(:mock_exam_attempt, started_at: 1.hour.ago, expires_at: 30.minutes.ago)
    in_grace = create(:mock_exam_attempt, started_at: 31.minutes.ago, expires_at: 1.minute.ago)
    running = create(:mock_exam_attempt)

    described_class.new.perform

    expect(expired.reload).to be_timed_out
    expect(in_grace.reload).to be_in_progress
    expect(running.reload).to be_in_progress
  end
end
