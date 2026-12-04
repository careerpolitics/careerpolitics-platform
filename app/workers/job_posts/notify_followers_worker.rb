module JobPosts
  # A job was published: one push to the people who follow any of its tags and turned job alerts on
  # (mobile_job_notifications, off by default), under the shared daily limit for pushes from follows. No bell:
  # a tag follow never makes one (as for posts).
  class NotifyFollowersWorker
    include Sidekiq::Job

    sidekiq_options queue: :medium_priority, retry: 3

    def perform(job_post_id)
      job_post = JobPost.find_by(id: job_post_id)
      return unless job_post&.available?

      PushNotifications::FollowerPush.call(
        follower_ids: Follows::TagAudience.call(tag_names: job_post.tag_names, exclude_user_ids: [job_post.user_id]),
        preference_key: :mobile_job_notifications,
        payload_builder: PushNotifications::Payload::JobPostPayload.new(job_post: job_post),
      )
    end
  end
end
