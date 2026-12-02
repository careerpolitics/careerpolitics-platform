# Percentile and rank on submit count the ranked, finished attempts of a test above / below a score
class AddMockExamRankingIndex < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :mock_exam_attempts, %i[mock_exam_template_id total_score], where: "ranked AND status IN (1, 2)",
                                                                         algorithm: :concurrently,
                                                                         name: "idx_mock_attempts_ranking"
    add_index :mock_exam_attempts, %i[mock_exam_template_id submitted_at], algorithm: :concurrently,
                                                                          name: "idx_mock_attempts_template_submitted"
  end
end
