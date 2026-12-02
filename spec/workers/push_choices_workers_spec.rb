require "rails_helper"

RSpec.describe "Push notifications chosen in Settings" do
  before do
    allow(PushNotifications::UnifiedNotifier).to receive(:call)
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
  end

  describe JobPosts::DailyDigestWorker do
    it "sends one digest of the day's jobs to followers who chose it (the default)" do
      create(:tag, name: "ssc")
      follower = create(:user)
      follower.follow(Tag.find_by(name: "ssc"))
      create(:job_post, category: "ssc", title: "SSC CGL 2026", published_at: 2.hours.ago)
      create(:job_post, category: "ssc", title: "SSC GD 2027", published_at: 3.hours.ago)

      described_class.new.perform(true)

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).with(hash_including(user_ids: [follower.id])) do |args|
        payload = args[:payload_builder].build
        expect(payload[:title]).to eq("2 new jobs in #ssc")
        expect(payload[:body]).to include("SSC CGL 2026")
      end
    end

    it "does nothing outside the chosen hour" do
      allow(Settings::General).to receive(:push_job_digest_hour_utc).and_return((Time.current.utc.hour + 1) % 24)

      described_class.new.perform

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end
  end

  describe JobPosts::DeadlineRemindersWorker do
    it "reminds the people who saved an open form, once, the day before its last date" do
      job = create(:job_post, :online_form, deadline_at: 1.day.from_now)
      saver = create(:user)
      create(:saved_job, user: saver, job_post: job)

      2.times { described_class.new.perform }

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).once.with(hash_including(user_ids: [saver.id]))
    end
  end

  describe MockExams::NotifyNewSetWorker do
    it "tells the tag's followers about a new set, once" do
      tag = create(:tag, name: "ssc")
      follower = create(:user)
      follower.follow(tag)
      template = create(:mock_exam_template, tag: tag)

      2.times { described_class.new.perform(template.id, 3) }

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).once
        .with(hash_including(user_ids: [follower.id], preference_key: :mobile_mock_exam_notifications))
    end
  end

  describe MockExams::FinishReminderWorker do
    it "reminds someone who left a test with time left, once" do
      attempt = create(:mock_exam_attempt, started_at: 20.minutes.ago, expires_at: 40.minutes.from_now)

      2.times { described_class.new.perform }

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).once.with(hash_including(user_ids: [attempt.user_id]))
    end

    it "leaves someone who is answering alone" do
      attempt = create(:mock_exam_attempt, started_at: 20.minutes.ago, expires_at: 40.minutes.from_now)
      create(:mock_exam_response, mock_exam_attempt: attempt, updated_at: 1.minute.ago)

      described_class.new.perform

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end
  end

  describe Articles::NotifyFollowersPushWorker do
    it "pushes only to followers who opted in" do
      author = create(:user)
      opted_in = create(:user)
      other = create(:user)
      [opted_in, other].each { |user| user.follow(author) }
      opted_in.notification_setting.update!(mobile_followed_post_notifications: true)
      article = create(:article, user: author, published: true)

      described_class.new.perform(article.id)

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).with(hash_including(user_ids: [opted_in.id]))
    end
  end
end
