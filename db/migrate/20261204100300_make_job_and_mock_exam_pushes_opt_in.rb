# Pushes about new jobs and mock tests in followed tags are opt-in, like posts. Nobody relies on them yet, so
# existing settings are switched off too (the "finish your test" reminder no longer depends on this setting).
class MakeJobAndMockExamPushesOptIn < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  BATCH_SIZE = 10_000

  def up
    change_column_default :users_notification_settings, :mobile_job_notifications, from: true, to: false
    change_column_default :users_notification_settings, :mobile_mock_exam_notifications, from: true, to: false

    safety_assured do
      loop do
        updated = exec_update(<<~SQL.squish)
          UPDATE users_notification_settings SET mobile_job_notifications = FALSE, mobile_mock_exam_notifications = FALSE
          WHERE id IN (SELECT id FROM users_notification_settings
                       WHERE mobile_job_notifications OR mobile_mock_exam_notifications LIMIT #{BATCH_SIZE})
        SQL
        break if updated.zero?
      end
    end
  end

  def down
    change_column_default :users_notification_settings, :mobile_job_notifications, from: false, to: true
    change_column_default :users_notification_settings, :mobile_mock_exam_notifications, from: false, to: true
  end
end
