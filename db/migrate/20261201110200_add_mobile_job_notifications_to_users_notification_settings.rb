# Push notifications for jobs: new posts in followed tags, new stages of saved jobs
class AddMobileJobNotificationsToUsersNotificationSettings < ActiveRecord::Migration[8.0]
  def change
    add_column :users_notification_settings, :mobile_job_notifications, :boolean, default: true, null: false
  end
end
