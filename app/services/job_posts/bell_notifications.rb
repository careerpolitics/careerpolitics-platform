module JobPosts
  # The site's bell for jobs, next to the pushes: a new job in a followed tag, a new stage of a saved job.
  # Written in bulk (followers of a busy tag can be many); one notification per person, job and action.
  module BellNotifications
    module_function

    # [action] "job_alert" or "job_update"
    def call(job_post:, user_ids:, action:, update: nil)
      user_ids = user_ids.uniq
      return if user_ids.empty?

      now = Time.current
      data = {
        "job" => { "id" => job_post.id, "title" => job_post.title, "path" => job_post.path,
                   "organization" => job_post.organization_name },
        "tag" => job_post.tag&.name,
        "stage" => update && { "title" => update.display_title, "kind" => update.kind,
                               "date" => update.event_date&.iso8601 },
        "last_date" => (job_post.deadline_at&.to_date&.iso8601 if job_post.online_form?)
      }.compact
      rows = user_ids.map do |user_id|
        { user_id: user_id, notifiable_id: job_post.id, notifiable_type: "JobPost", action: action,
          json_data: data, notified_at: now, read: false, created_at: now, updated_at: now }
      end
      # A new stage replaces the job's previous bell entry for that person (unique per person, job and action)
      rows.each_slice(1000) do |slice|
        Notification.upsert_all(slice, unique_by: :index_notifications_on_user_notifiable_and_action_not_null,
                                       update_only: %i[json_data notified_at read updated_at])
      end
      User.where(id: user_ids).update_all(last_notification_activity: now) # rubocop:disable Rails/SkipsModelValidations
    rescue ArgumentError, ActiveRecord::StatementInvalid => e
      # No matching unique index (older schema): one at a time
      Rails.logger.warn("JobPosts::BellNotifications bulk write failed (#{e.class}); writing one by one")
      user_ids.each do |user_id|
        notification = Notification.find_or_initialize_by(user_id: user_id, notifiable: job_post, action: action)
        notification.update(json_data: data, notified_at: now, read: false)
      end
    end
  end
end
