# The new push types, each with the person's own choice (Settings -> Notifications)
class AddPushChoicesToNotificationSettings < ActiveRecord::Migration[8.0]
  def change
    # New jobs in followed tags: 0 instant, 1 daily digest (default), 2 off
    add_column :users_notification_settings, :mobile_job_alert_mode, :integer, default: 1, null: false
    add_column :users_notification_settings, :mobile_job_deadline_reminders, :boolean, default: true, null: false
    add_column :users_notification_settings, :mobile_mock_exam_notifications, :boolean, default: true, null: false
    add_column :users_notification_settings, :mobile_followed_post_notifications, :boolean, default: false, null: false
    add_column :users_notification_settings, :mobile_weekly_digest, :boolean, default: true, null: false
  end
end
