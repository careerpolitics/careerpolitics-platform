# Columns the models have ignored since the 2026-12-01 release (deployed 2026-12-05):
# - job_posts.published / approved: replaced by `status`; category: replaced by the tags
# - mock_exam_templates.exam_category: replaced by the tag
# - users_notification_settings.mobile_job_alert_mode / mobile_job_deadline_reminders: the daily job digest and the
#   deadline reminders are gone (job pushes from followed tags are opt-in)
# Their indexes go with them. The models keep ignoring the names until the release after this one, so code that is
# still running during the deploy never sees a column disappear.
class DropReplacedJobAndMockExamColumns < ActiveRecord::Migration[8.0]
  def change
    safety_assured do
      remove_column :job_posts, :published, :boolean, default: false
      remove_column :job_posts, :approved, :boolean, default: false, null: false
      remove_column :job_posts, :category, :string
      remove_column :mock_exam_templates, :exam_category, :integer, default: 0, null: false
      remove_column :users_notification_settings, :mobile_job_alert_mode, :integer, default: 1, null: false
      remove_column :users_notification_settings, :mobile_job_deadline_reminders, :boolean, default: true, null: false
    end
  end
end
