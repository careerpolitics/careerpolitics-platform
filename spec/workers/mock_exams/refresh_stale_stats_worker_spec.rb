require "rails_helper"

RSpec.describe MockExams::RefreshStaleStatsWorker do
  before { allow(MockExams::RefreshTemplateStatsWorker).to receive(:perform_async) }

  it "refreshes only tests with attempts since their last refresh" do
    fresh = create(:mock_exam_template)
    create(:mock_exam_attempt, :submitted, mock_exam_template: fresh, submitted_at: 1.minute.ago)
    current = create(:mock_exam_template)
    create(:mock_exam_attempt, :submitted, mock_exam_template: current, submitted_at: 1.hour.ago)
    create(:mock_exam_template_stat, mock_exam_template: current, last_refreshed_at: 10.minutes.ago)

    described_class.new.perform

    expect(MockExams::RefreshTemplateStatsWorker).to have_received(:perform_async).with(fresh.id)
    expect(MockExams::RefreshTemplateStatsWorker).not_to have_received(:perform_async).with(current.id)
  end
end
