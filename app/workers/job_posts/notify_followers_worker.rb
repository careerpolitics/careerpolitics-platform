module JobPosts
  # A job was published: tell the people who follow its category's tag and chose "Right away" for job alerts
  # (the others get it in the daily digest, JobPosts::DailyDigestWorker). At most
  # Settings::General.push_job_alert_daily_limit per person per day, so a busy tag doesn't flood anyone.
  class NotifyFollowersWorker
    include Sidekiq::Job

    sidekiq_options queue: :medium_priority, retry: 3

    def perform(job_post_id)
      job_post = JobPost.find_by(id: job_post_id)
      return unless job_post&.available?

      tag = job_post.tag
      return unless tag

      follower_ids = Follow.where(followable_id: tag.id, followable_type: %w[ActsAsTaggableOn::Tag Tag],
                                  follower_type: "User")
        .where.not(follower_id: job_post.user_id)
        .distinct.pluck(:follower_id)
      # The bell for every follower, whatever their push choice
      JobPosts::BellNotifications.call(job_post: job_post, user_ids: follower_ids, action: "job_alert")
      instant_ids = Users::NotificationSetting.where(user_id: follower_ids, mobile_job_notifications: true)
        .job_alerts_instant.pluck(:user_id)
      user_ids = instant_ids.select { |user_id| under_daily_limit?(user_id) }
      return if user_ids.empty?

      PushNotifications::UnifiedNotifier.call(
        user_ids: user_ids,
        payload_builder: PushNotifications::Payload::JobPostPayload.new(job_post: job_post),
        preference_key: :mobile_job_notifications,
      )
    end

    private

    def under_daily_limit?(user_id)
      key = "job_alerts:#{user_id}:#{Time.zone.today}"
      Rails.cache.increment(key, 1, expires_in: 1.day).to_i <= Settings::General.push_job_alert_daily_limit.to_i
    end
  end
end
