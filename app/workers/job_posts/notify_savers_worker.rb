module JobPosts
  # A saved job moved to its next stage (admit card, result…): tell the people who saved it
  # (push; mobile_job_notifications). Saving a job is following it.
  class NotifySaversWorker
    include Sidekiq::Job

    sidekiq_options queue: :medium_priority, retry: 3

    def perform(job_post_update_id)
      update = JobPostUpdate.find_by(id: job_post_update_id)
      return unless update

      job_post = update.job_post
      user_ids = job_post.saved_jobs.pluck(:user_id)
      return if user_ids.empty?

      JobPosts::BellNotifications.call(job_post: job_post, user_ids: user_ids, action: "job_update", update: update)

      PushNotifications::UnifiedNotifier.call(
        user_ids: user_ids,
        payload_builder: PushNotifications::Payload::JobPostPayload.new(job_post: job_post, update: update),
        preference_key: :mobile_job_notifications,
      )
    end
  end
end
