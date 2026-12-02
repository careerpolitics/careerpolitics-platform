# Statuses and expiry for existing posts, from the old flags and deadline. Runs once; small table.
class BackfillJobPostStatus < ActiveRecord::Migration[8.0]
  def up
    safety_assured do
      execute <<~SQL.squish
        UPDATE job_posts SET status = CASE
          WHEN published AND approved AND deadline_at IS NOT NULL AND deadline_at < NOW() - INTERVAL '30 days' THEN 'archived'
          WHEN published AND approved AND deadline_at IS NOT NULL AND deadline_at < NOW() THEN 'expired'
          WHEN published AND approved THEN 'published'
          WHEN approved THEN 'draft'
          ELSE 'pending'
        END
      SQL
      execute <<~SQL.squish
        UPDATE job_posts SET expires_at = date_trunc('day', deadline_at) + INTERVAL '1 day'
        WHERE deadline_at IS NOT NULL AND expires_at IS NULL
      SQL
    end
  end

  def down
    # The old flags are kept in sync by the model, so there's nothing to undo
  end
end
