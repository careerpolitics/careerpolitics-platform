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

    it "notifies the people who saved the post" do
      allow(JobPosts::NotifySaversWorker).to receive(:perform_async)

      update = create(:job_post_update, job_post: create(:job_post))

      expect(JobPosts::NotifySaversWorker).to have_received(:perform_async).with(update.id)
    end
  end

  describe "#display_title" do
    it "falls back to the stage name" do
      expect(build(:job_post_update, kind: "medical", title: nil).display_title).to eq("Medical exam")
      expect(build(:job_post_update, title: "Mains admit card").display_title).to eq("Mains admit card")
    end
  end

  it "keeps a job open when an exam stage is added after its last date" do
    allow(JobPosts::NotifySaversWorker).to receive(:perform_async)
    job = create(:job_post, :online_form, deadline_at: 10.days.ago, status: "expired")

    create(:job_post_update, job_post: job, kind: "exam", event_date: 20.days.from_now.to_date)

    expect(job.reload).to be_status_published
    expect(job.expires_at).to be > 20.days.from_now
  end
end
