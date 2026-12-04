require "rails_helper"

RSpec.describe "Job notifications" do
  let(:memory_cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    allow(Rails).to receive(:cache).and_return(memory_cache)
    allow(PushNotifications::UnifiedNotifier).to receive(:call)
  end

  describe JobPosts::NotifyFollowersWorker, type: :worker do
    let(:bpsc) { create(:tag, name: "bpsc") }
    let(:bihar) { create(:tag, name: "bihar") }
    let(:follower) { create(:user) }
    let(:job_post) { create(:job_post, tag_list: [bpsc.name, bihar.name]) }

    before do
      follower.follow(bpsc)
      follower.follow(bihar)
    end

    it "sends nothing to followers who haven't turned job alerts on (off by default)" do
      described_class.new.perform(job_post.id)

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end

    it "pushes once to an opted-in follower of several of the job's tags, without a bell" do
      follower.notification_setting.update!(mobile_job_notifications: true)

      expect { described_class.new.perform(job_post.id) }.not_to change(Notification, :count)

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).once.with(hash_including(
        user_ids: [follower.id], preference_key: :mobile_job_notifications,
      ))
    end

    it "shares one daily limit with the other pushes that come from follows" do
      follower.notification_setting.update!(mobile_job_notifications: true)
      Settings::General.push_followed_posts_daily_limit.to_i.times { PushNotifications::DailyCap.take([follower.id]) }

      described_class.new.perform(job_post.id)

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end

    it "sends nothing to the people who only saved the job" do
      saver = create(:user)
      saver.notification_setting.update!(mobile_job_notifications: true)
      create(:saved_job, user: saver, job_post: job_post)

      described_class.new.perform(job_post.id)

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end

    it "does nothing for posts that aren't public or have no tags" do
      follower.notification_setting.update!(mobile_job_notifications: true)

      described_class.new.perform(create(:job_post, :pending, tag_list: [bpsc.name]).id)
      described_class.new.perform(create(:job_post).id)

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end

    it "is queued when a post is first published" do
      allow(described_class).to receive(:perform_async)
      post = create(:job_post, :pending, tag_list: [bpsc.name])

      post.update!(status: "published")

      expect(described_class).to have_received(:perform_async).with(post.id)
    end
  end

  describe JobPosts::AnnounceStageWorker, type: :worker do
    let(:tag) { create(:tag, name: "bpsc") }
    let(:follower) { create(:user) }
    let(:job_post) { create(:job_post, tag_list: [tag.name]) }

    before do
      follower.follow(tag)
      follower.notification_setting.update!(mobile_job_notifications: true)
    end

    it "pushes an announced stage to opted-in followers, once per stage and date" do
      update = create(:job_post_update, job_post: job_post, kind: "admit_card")

      2.times { described_class.new.perform(update.id) }

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).once.with(hash_including(user_ids: [follower.id]))
    end

    it "says a postponed date changed" do
      update = create(:job_post_update, job_post: job_post, kind: "exam", title: "Prelims exam",
                                        event_date: Date.new(2026, 9, 28))

      described_class.new.perform(update.id, "2026-09-10")

      expect(PushNotifications::UnifiedNotifier).to have_received(:call) do |args|
        payload = args[:payload_builder].build
        expect(payload[:title]).to eq("Prelims exam: date changed")
        expect(payload[:body]).to include("→")
      end
    end
  end

  describe PushNotifications::Payload::JobPostPayload do
    it "names the stage, opens the page at it, and groups by job" do
      job_post = create(:job_post, title: "UPSC Civil Services 2026")
      update = create(:job_post_update, job_post: job_post, kind: "admit_card", title: nil)

      payload = described_class.new(job_post: job_post, update: update).build

      expect(payload).to include(notification_type: "job_update", title: "New update: Admit card",
                                 group_key: "job_#{job_post.id}")
      expect(payload[:body]).to include("UPSC Civil Services 2026")
      expect(payload.to_json).to include("#stage-#{update.id}")
    end

    it "says when a new date is to be announced" do
      job_post = create(:job_post)
      update = create(:job_post_update, job_post: job_post, kind: "exam", title: "Prelims exam", event_date: nil)

      payload = described_class.new(job_post: job_post, update: update, previous_date: Date.new(2026, 9, 28)).build

      expect(payload[:title]).to eq("Prelims exam: new date to be announced")
    end
  end
end
