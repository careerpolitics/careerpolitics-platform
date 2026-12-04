module JobPosts
  # The team ticked "Announce to tag followers" on a stage (admit card out, exam postponed or cancelled, form
  # reopened, result): the same audience and limit as a new job (JobPosts::NotifyFollowersWorker). Once per stage and
  # date, so saving the same stage twice doesn't push twice.
  class AnnounceStageWorker
    include Sidekiq::Job

    sidekiq_options queue: :medium_priority, retry: 3

    # [previous_date] ISO date the stage had before this edit ("10 Sep → 28 Sep"), if its date changed
    def perform(job_post_update_id, previous_date = nil)
      update = JobPostUpdate.find_by(id: job_post_update_id)
      return unless update&.job_post&.available?
      return unless Rails.cache.write("job_stage_announced/#{update.id}/#{update.event_date || 'tba'}", 1,
                                      expires_in: 60.days, unless_exist: true)

      job_post = update.job_post
      PushNotifications::FollowerPush.call(
        follower_ids: Follows::TagAudience.call(tag_names: job_post.tag_names, exclude_user_ids: [job_post.user_id]),
        preference_key: :mobile_job_notifications,
        payload_builder: PushNotifications::Payload::JobPostPayload.new(
          job_post: job_post, update: update, previous_date: previous_date.presence && Date.iso8601(previous_date),
        ),
      )
    end
  end
end
