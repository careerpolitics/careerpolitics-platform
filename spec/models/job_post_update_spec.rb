require "rails_helper"

RSpec.describe JobPostUpdate, type: :model do
  let(:job_post) { create(:job_post, :online_form, deadline_at: 5.days.ago) }

  it "only accepts known stages and http(s) links" do
    expect(build(:job_post_update, kind: "admit_card")).to be_valid
    expect(build(:job_post_update, kind: "lottery")).not_to be_valid
    expect(build(:job_post_update, url: "javascript:alert(1)")).not_to be_valid
  end

  describe "adding a stage" do
    it "becomes the post's listing type and current stage, and sets the exam date" do
      update = create(:job_post_update, job_post: job_post, kind: "admit_card", event_date: 10.days.from_now.to_date)

      job_post.reload
      expect(job_post.post_type).to eq("admit_card")
      expect(job_post.current_update).to eq(update)
      expect(job_post.exam_date).to eq(10.days.from_now.to_date)
      expect(job_post.display_status).to eq(:exam)
    end

    it "keeps the post current until the stage is over" do
      create(:job_post_update, job_post: job_post, kind: "result", event_date: Time.zone.today)

      expect(job_post.reload.expires_at.to_date).to eq(Time.zone.today + JobPostUpdate::ANNOUNCEMENT_DAYS)
    end

    it "brings back a closed post: the recruitment moved on" do
      job_post.update!(status: "expired")

      create(:job_post_update, job_post: job_post, kind: "admit_card", event_date: 10.days.from_now.to_date)

      expect(job_post.reload).to be_status_published
    end

    it "notifies no one by default: saving a job is a bookmark" do
      allow(JobPosts::AnnounceStageWorker).to receive(:perform_async)
      create(:saved_job, job_post: job_post)

      create(:job_post_update, job_post: job_post)

      expect(JobPosts::AnnounceStageWorker).not_to have_received(:perform_async)
    end

    it "is announced to the tag's followers when the team ticks Announce" do
      allow(JobPosts::AnnounceStageWorker).to receive(:perform_async)

      update = create(:job_post_update, job_post: job_post, announce: true)

      expect(JobPosts::AnnounceStageWorker).to have_received(:perform_async).with(update.id, nil)
    end
  end

  describe "editing a stage" do
    it "passes the old date along when a postponement is announced" do
      update = create(:job_post_update, job_post: job_post, kind: "exam", event_date: Date.new(2026, 9, 10))
      allow(JobPosts::AnnounceStageWorker).to receive(:perform_async)

      update.update!(event_date: Date.new(2026, 9, 28), notes: "Postponed from 10 Sep", announce: true)

      expect(JobPosts::AnnounceStageWorker).to have_received(:perform_async).with(update.id, "2026-09-10")
    end

    it "may have no date (to be announced); an exam-like stage then keeps the post open" do
      update = create(:job_post_update, job_post: job_post, kind: "exam", event_date: nil)

      expect(update).to be_open_ended
      expect(build(:job_post_update, kind: "result", event_date: nil)).not_to be_open_ended
    end
  end

  describe "#current_until" do
    it "ends an online form the day after its last date, anything else after ANNOUNCEMENT_DAYS" do
      date = Date.new(2026, 12, 10)

      expect(build(:job_post_update, kind: "online_form", event_date: date).current_until).to eq(date + 1.day)
      expect(build(:job_post_update, kind: "exam", event_date: date).current_until).to eq(date + JobPostUpdate::ANNOUNCEMENT_DAYS)
    end
  end

  describe "#display_title" do
    it "falls back to the stage name" do
      expect(build(:job_post_update, kind: "medical", title: nil).display_title).to eq("Medical exam")
      expect(build(:job_post_update, title: "Mains admit card").display_title).to eq("Mains admit card")
    end
  end

  it "keeps a job open when an exam stage is added after its last date" do
    job = create(:job_post, :online_form, deadline_at: 10.days.ago, status: "expired")

    create(:job_post_update, job_post: job, kind: "exam", event_date: 20.days.from_now.to_date)

    expect(job.reload).to be_status_published
    expect(job.expires_at).to be > 20.days.from_now
  end

  it "says which stages are announced by default" do
    expect(described_class.announced_by_default?("admit_card")).to be(true)
    expect(described_class.announced_by_default?("other")).to be(true)
    expect(described_class.announced_by_default?("answer_key")).to be(false)
  end

  describe "a stage over several days" do
    let(:job) { create(:job_post) }

    it "shows from – to, and one date for a one-day stage" do
      period = build(:job_post_update, job_post: job, starts_on: Date.new(2027, 1, 12), event_date: Date.new(2027, 1, 20))
      day = build(:job_post_update, job_post: job, starts_on: nil, event_date: Date.new(2027, 1, 12))

      expect(period.dates_text).to eq("#{I18n.l(Date.new(2027, 1, 12), format: :long)} – #{I18n.l(Date.new(2027, 1, 20), format: :long)}")
      expect(day.dates_text).to eq(I18n.l(Date.new(2027, 1, 12), format: :long))
      expect(build(:job_post_update, job_post: job, event_date: nil).dates_text).to be_nil
    end

    it "needs the last day, after the first one" do
      expect(build(:job_post_update, job_post: job, starts_on: Date.new(2027, 1, 20), event_date: Date.new(2027, 1, 12))).not_to be_valid
      expect(build(:job_post_update, job_post: job, starts_on: Date.new(2027, 1, 12), event_date: nil)).not_to be_valid
    end

    it "treats a period of one day as that day" do
      stage = create(:job_post_update, job_post: job, starts_on: Date.new(2027, 1, 12), event_date: Date.new(2027, 1, 12))

      expect(stage.starts_on).to be_nil
    end

    it "gives the post its exam date from the first day of the exams" do
      create(:job_post_update, job_post: job, kind: "exam", starts_on: Date.new(2027, 1, 12), event_date: Date.new(2027, 1, 20))

      expect(job.reload.exam_date.to_date).to eq(Date.new(2027, 1, 12))
    end
  end
end
