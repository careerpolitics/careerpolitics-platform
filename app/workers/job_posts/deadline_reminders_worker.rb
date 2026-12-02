module JobPosts
  # Reminds the people who saved an open online form a few days before its last date
  # (Settings::General.push_job_deadline_reminder_days, e.g. 3 and 1 days). Run by JobPosts::DailyDigestWorker.
  class DeadlineRemindersWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: 1

    def perform
      reminder_days.each do |days|
        date = Time.zone.today + days
        JobPost.available.by_post_type("online_form")
          .where(deadline_at: date.beginning_of_day..date.end_of_day)
          .find_each { |job| remind(job, days) }
      end
    end

    private

    def reminder_days
      Settings::General.push_job_deadline_reminder_days.to_s.split(",").map(&:to_i).select(&:positive?).uniq
    end

    def remind(job, days)
      user_ids = job.saved_jobs.pluck(:user_id).select do |user_id|
        Rails.cache.write("job_deadline_reminder/#{job.id}/#{days}/#{user_id}", 1, expires_in: 3.days, unless_exist: true)
      end
      user_ids = Users::NotificationSetting.where(user_id: user_ids, mobile_job_deadline_reminders: true).pluck(:user_id)
      return if user_ids.empty?

      PushNotifications::UnifiedNotifier.call(
        user_ids: user_ids,
        payload_builder: PushNotifications::Payload::SimplePayload.new(
          :job_deadline,
          title: I18n.t("services.notifications.push_notifications.job.deadline_title", count: days, title: job.title),
          body: I18n.t("services.notifications.push_notifications.job.deadline_body",
                       date: I18n.l(job.deadline_at.to_date, format: :long)),
          path: job.path, target_type: "JobPost", target_id: job.id, group_key: "job_#{job.id}",
        ),
        preference_key: :mobile_job_notifications,
      )
    end
  end
end
