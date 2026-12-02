module JobPosts
  # Once a day (at Settings::General.push_job_digest_hour_utc): one push per person with the new jobs of the last
  # day in the tags they follow ("5 new jobs in #ssc and #banking"), for people who chose the daily digest; then
  # the deadline reminders for saved jobs. Runs hourly; does its work in the chosen hour only.
  class DailyDigestWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: 1, lock: :until_executed

    def perform(force = false)
      return unless force || Time.current.utc.hour == Settings::General.push_job_digest_hour_utc.to_i

      send_digests
      JobPosts::DeadlineRemindersWorker.new.perform
    end

    private

    def send_digests
      jobs_by_tag = new_jobs_by_tag
      return if jobs_by_tag.empty?

      tags = Tag.where(name: jobs_by_tag.keys).index_by(&:id)
      follows = Follow.where(followable_id: tags.keys, followable_type: %w[ActsAsTaggableOn::Tag Tag], follower_type: "User")
        .pluck(:follower_id, :followable_id)
      wanted = Users::NotificationSetting.where(user_id: follows.map(&:first).uniq, mobile_job_notifications: true)
        .job_alerts_daily_digest.pluck(:user_id).to_set

      follows.group_by(&:first).each do |user_id, rows|
        next unless wanted.include?(user_id)

        tag_names = rows.map { |(_, tag_id)| tags[tag_id].name }.uniq.sort
        jobs = tag_names.flat_map { |name| jobs_by_tag[name] }.uniq
        send_digest(user_id, tag_names, jobs)
      end
    end

    # Jobs published in the last day, by the tag of their category
    def new_jobs_by_tag
      JobPost.available.where(published_at: 1.day.ago..).order(published_at: :desc).to_a
        .group_by { |job| JobPost::CATEGORY_TAGS[job.category] }
        .except(nil)
    end

    def send_digest(user_id, tag_names, jobs)
      tags_text = tag_names.first(2).map { |name| "##{name}" }.to_sentence
      categories = JobPost::CATEGORY_TAGS.select { |_category, tag| tag_names.include?(tag) }.keys
      path = categories.one? ? "/jobs?category=#{categories.first}" : "/jobs"
      PushNotifications::UnifiedNotifier.call(
        user_ids: [user_id],
        payload_builder: PushNotifications::Payload::SimplePayload.new(
          :job_digest,
          title: I18n.t("services.notifications.push_notifications.job.digest_title", count: jobs.size, tags: tags_text),
          body: jobs.first(3).map(&:title).join(" · "),
          path: path, target_type: "JobDigest", target_id: Time.zone.today.to_s, group_key: "job_digest",
        ),
        preference_key: :mobile_job_notifications,
      )
    end
  end
end
