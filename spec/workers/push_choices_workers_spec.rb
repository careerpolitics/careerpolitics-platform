require "rails_helper"

RSpec.describe "Push notifications chosen in Settings" do
  before do
    allow(PushNotifications::UnifiedNotifier).to receive(:call)
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
  end

  describe MockExams::NotifyNewSetWorker do
    let(:tag) { create(:tag, name: "ssc") }
    let(:follower) { create(:user) }

    before { follower.follow(tag) }

    it "tells the tag's opted-in followers about a new set, once" do
      follower.notification_setting.update!(mobile_mock_exam_notifications: true)
      template = create(:mock_exam_template, tag: tag)

      2.times { described_class.new.perform(template.id, 3) }

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).once
        .with(hash_including(user_ids: [follower.id], preference_key: :mobile_mock_exam_notifications))
    end

    it "sends nothing to followers who haven't turned mock test alerts on (off by default)" do
      template = create(:mock_exam_template, tag: tag)

      described_class.new.perform(template.id, 3)

      expect(PushNotifications::UnifiedNotifier).not_to have_received(:call)
    end

    it "announces a test published with sets already in it as a new mock test" do
      follower.notification_setting.update!(mobile_mock_exam_notifications: true)
      template = create(:mock_exam_template, tag: tag)

      described_class.new.perform(template.id, nil)

      expect(PushNotifications::UnifiedNotifier).to have_received(:call) do |args|
        expect(args[:payload_builder].build[:title]).to eq("New mock test in #ssc")
      end
    end
  end

  describe MockExamTemplate do
    it "queues the new-test push when a hidden test with published sets is published" do
      allow(MockExams::NotifyNewSetWorker).to receive(:perform_async)
      template = create(:mock_exam_template, published: false)
      create(:mock_exam_question, mock_exam_template: template, pool_set: 1, set_published: true)

      template.update!(published: true)

      expect(MockExams::NotifyNewSetWorker).to have_received(:perform_async).with(template.id, nil)
    end
  end

  describe MockExams::FinishReminderWorker do
    it "reminds someone who left a test with time left, once, whatever their new-test alert setting" do
      attempt = create(:mock_exam_attempt, started_at: 20.minutes.ago, expires_at: 40.minutes.from_now)

      2.times { described_class.new.perform }

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).once
        .with(hash_including(user_ids: [attempt.user_id], preference_key: nil))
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

  describe PushNotifications::DailyCap do
    it "is one limit for every push that comes from follows" do
      user = create(:user)
      limit = Settings::General.push_followed_posts_daily_limit.to_i

      allowed = Array.new(limit + 2) { described_class.take([user.id]) }.count(&:any?)

      expect(allowed).to eq(limit)
    end
  end

  describe Follows::TagAudience do
    it "lists the followers of any of the tags once each, without the excluded people" do
      bpsc = create(:tag, name: "bpsc")
      bihar = create(:tag, name: "bihar")
      both = create(:user)
      one = create(:user)
      author = create(:user)
      [bpsc, bihar].each { |tag| both.follow(tag) }
      one.follow(bihar)
      author.follow(bpsc)

      expect(described_class.call(tag_names: %w[bpsc bihar], exclude_user_ids: [author.id]))
        .to contain_exactly(both.id, one.id)
    end
  end

  describe Notifications::WeeklyDigestWorker do
    it "includes the week's new jobs in the person's tags, even without new posts" do
      tag = create(:tag, name: "bpsc")
      user = create(:user)
      user.follow(tag)
      create(:device, user: user)
      create(:job_post, :online_form, tag_list: %w[bpsc], published_at: 2.days.ago, deadline_at: 3.days.from_now)

      described_class.new.perform(true)

      expect(PushNotifications::UnifiedNotifier).to have_received(:call).with(hash_including(user_ids: [user.id])) do |args|
        expect(args[:payload_builder].build[:body]).to include("1 new job (1 closes this week)")
      end
    end
  end
end
