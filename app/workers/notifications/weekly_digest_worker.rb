module Notifications
  # Once a week (Settings::General.push_weekly_digest_wday / _hour_utc): a push with the week's top posts in the
  # tags each person follows, plus the new jobs and new mock tests in those tags (mobile_weekly_digest, on by default).
  # It carries everything from follows, so someone with instant pushes off still hears once a week. Runs hourly;
  # does its work in the chosen hour.
  class WeeklyDigestWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: false, lock: :until_executed

    POSTS_PER_TAG = 5

    def perform(force = false)
      now = Time.current.utc
      unless force
        return unless now.wday == Settings::General.push_weekly_digest_wday.to_i &&
                      now.hour == Settings::General.push_weekly_digest_hour_utc.to_i
      end

      week = now.to_date.cweek
      top_by_tag = {}
      recipients.find_each do |setting|
        next unless Rails.cache.write("weekly_digest/#{week}/#{setting.user_id}", 1, expires_in: 8.days, unless_exist: true)

        tag_names = setting.user.cached_followed_tag_names.first(10)
        next if tag_names.empty?

        posts = tag_names.flat_map { |name| top_by_tag[name] ||= top_posts(name) }.uniq.sort_by { |post| -post.public_reactions_count }.first(3)
        jobs = new_jobs(tag_names)
        tests = new_mock_test_count(tag_names)
        next if posts.empty? && jobs.empty? && tests.zero?

        send_digest(setting.user_id, tag_names, posts, jobs, tests)
      end
    end

    private

    # People with the digest on and the app installed
    def recipients
      Users::NotificationSetting.where(mobile_weekly_digest: true)
        .where(user_id: Device.select(:user_id))
        .includes(:user)
    end

    def top_posts(tag_name)
      Article.published.cached_tagged_with(tag_name).where(published_at: 7.days.ago..)
        .order(public_reactions_count: :desc).limit(POSTS_PER_TAG).to_a
    end

    # Open jobs published this week in the tags
    def new_jobs(tag_names)
      JobPost.available.tagged_with_any(tag_names).where(published_at: 7.days.ago..).to_a
    end

    # Published mock tests in the tags with a set added this week
    def new_mock_test_count(tag_names)
      MockExamTemplate.active_published.tagged_with_any(tag_names)
        .where(id: MockExamQuestion.where(mock_exam_attempt_id: nil, set_published: true, created_at: 7.days.ago..)
                                   .select(:mock_exam_template_id))
        .count
    end

    def send_digest(user_id, tag_names, posts, jobs, tests)
      scope = "services.notifications.push_notifications.weekly_digest"
      tags = tag_names.first(2).map { |name| "##{name}" }.to_sentence
      PushNotifications::UnifiedNotifier.call(
        user_ids: [user_id],
        payload_builder: PushNotifications::Payload::SimplePayload.new(
          :weekly_digest,
          title: I18n.t(posts.any? ? "title" : "title_no_posts", scope: scope, tags: tags),
          body: digest_body(scope, posts, jobs, tests),
          path: digest_path(posts, jobs),
          target_type: "WeeklyDigest", target_id: Time.zone.today.cweek, group_key: "weekly_digest",
          image_url: posts.first&.main_image.presence,
        ),
        preference_key: :mobile_weekly_digest,
      )
    end

    # "Post A · Post B · 4 new jobs (1 closes this week) · 2 new mock tests"
    def digest_body(scope, posts, jobs, tests)
      parts = posts.map(&:title)
      if jobs.any?
        closing = jobs.count { |job| job.online_form? && job.days_left&.between?(0, 7) }
        parts << if closing.positive?
                   I18n.t("jobs_closing", scope: scope, count: jobs.size, closing: closing)
                 else
                   I18n.t("jobs", scope: scope, count: jobs.size)
                 end
      end
      parts << I18n.t("mock_tests", scope: scope, count: tests) if tests.positive?
      parts.join(" · ")
    end

    def digest_path(posts, jobs)
      return "/top/week" if posts.any?

      jobs.any? ? "/jobs?filter=following" : "/mock_exams"
    end
  end
end
