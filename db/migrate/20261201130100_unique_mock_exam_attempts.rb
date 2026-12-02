# One attempt in progress per person and test, one ranked (first) attempt per person and set, enforced by the
# database (a double tap on Start could create two)
class UniqueMockExamAttempts < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def up
    safety_assured do
      # Older duplicates from before Resume existed: the newest running attempt stays, the rest are abandoned
      execute <<~SQL.squish
        UPDATE mock_exam_attempts SET status = 3
        WHERE status = 0 AND id NOT IN (
          SELECT DISTINCT ON (user_id, mock_exam_template_id) id FROM mock_exam_attempts WHERE status = 0
          ORDER BY user_id, mock_exam_template_id, created_at DESC, id DESC
        )
      SQL
      execute <<~SQL.squish
        UPDATE mock_exam_attempts SET ranked = FALSE
        WHERE ranked AND id NOT IN (
          SELECT DISTINCT ON (user_id, mock_exam_template_id, pool_set) id FROM mock_exam_attempts WHERE ranked
          ORDER BY user_id, mock_exam_template_id, pool_set, started_at, id
        )
      SQL
    end
    add_index :mock_exam_attempts, %i[user_id mock_exam_template_id pool_set], unique: true, where: "ranked",
                                                                              algorithm: :concurrently,
                                                                              name: "idx_mock_attempts_one_ranked"
    add_index :mock_exam_attempts, %i[user_id mock_exam_template_id], unique: true, where: "status = 0",
                                                                    algorithm: :concurrently,
                                                                    name: "idx_mock_attempts_one_running"
  end

  def down
    remove_index :mock_exam_attempts, name: "idx_mock_attempts_one_running", algorithm: :concurrently
    remove_index :mock_exam_attempts, name: "idx_mock_attempts_one_ranked", algorithm: :concurrently
  end
end
