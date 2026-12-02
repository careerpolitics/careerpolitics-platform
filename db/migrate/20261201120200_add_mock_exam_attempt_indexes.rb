# Leaderboard / percentile (first attempts) and the job that closes attempts whose time ran out
class AddMockExamAttemptIndexes < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :mock_exam_attempts, %i[mock_exam_template_id ranked], algorithm: :concurrently,
                                                                    name: "idx_mock_attempts_template_ranked"
    add_index :mock_exam_attempts, %i[status expires_at], algorithm: :concurrently,
                                                         name: "idx_mock_attempts_status_expires"
  end
end
