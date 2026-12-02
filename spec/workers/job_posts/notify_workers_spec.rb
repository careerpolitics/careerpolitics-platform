require "rails_helper"

RSpec.describe "Job notifications" do
  describe JobPosts::NotifyFollowersWorker, type: :worker do
    let(:tag) { create(:tag, name: "ssc") }
    let(:follower) { create(:user) }
    let(:job_post) { create(:job_post, category: "ssc") }

    before do
      follower.follow(tag)
      # Job alerts default to the daily digest; this follower wants them right away
      follower.notification_setting.update!(mobile_job_alert_mode: :instant)
      allow(PushNotifications::UnifiedNotifier).to receive(:call)
    end

    it "leaves people who chose the daily digest to the digest" do
      follower.notification_setting.update!(mobile_job_alert_mode: :daily_digest)

      described_class.new.perform(job_post.id)

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end

    it "tells the followers of the category's tag" do
      described_class.new.perform(job_post.id)

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).with(hash_including(
        user_ids: [follower.id], preference_key: :mobile_job_notifications,
      ))
    end

    it "sends at most 3 job alerts a day to a person" do
      allow(Rails.cache).to receive(:increment).and_return(4)

      described_class.new.perform(job_post.id)

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end

    it "does nothing for posts that aren't public or have no tag" do
      described_class.new.perform(create(:job_post, :pending, category: "ssc").id)
      described_class.new.perform(create(:job_post, category: "other").id)

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end

    it "is queued when a post is first published" do
      allow(described_class).to receive(:perform_async)
      post = create(:job_post, :pending, category: "ssc")

      post.update!(status: "published")

      expect(described_class).to have_received(:perform_async).with(post.id)
    end
  end

  describe JobPosts::NotifySaversWorker, type: :worker do
    it "tells the people who saved the job about the new stage" do
      job_post = create(:job_post)
      saver = create(:user)
      create(:saved_job, user: saver, job_post: job_post)
      allow(JobPosts::NotifySaversWorker).to receive(:perform_async)
      update = create(:job_post_update, job_post: job_post)
      allow(PushNotifications::UnifiedNotifier).to receive(:call)

      described_class.new.perform(update.id)

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).with(hash_including(user_ids: [saver.id]))
    end
  end

  describe PushNotifications::Payload::JobPostPayload do
    it "names the stage and groups by job" do
      job_post = create(:job_post, title: "UPSC Civil Services 2026")
      allow(JobPosts::NotifySaversWorker).to receive(:perform_async)
      update = create(:job_post_update, job_post: job_post, kind: "admit_card", title: nil)

      payload = described_class.new(job_post: job_post, update: update).build

      expect(payload).to include(notification_type: "job_update", title: "New update: Admit card", group_key: "job_#{job_post.id}")
      expect(payload[:body]).to include("UPSC Civil Services 2026")
    end
  end
end
