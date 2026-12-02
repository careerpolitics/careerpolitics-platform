# Mock exams: questions come from the bank (no copy per attempt; the response keeps the order), "not visited"
# in the palette, first attempts for the leaderboard, timed sections
class AddBankAndTimingToMockExams < ActiveRecord::Migration[8.0]
  def change
    add_column :mock_exam_responses, :position, :integer
    add_column :mock_exam_responses, :visited_at, :datetime
    add_column :mock_exam_attempts, :ranked, :boolean, default: false, null: false
    add_column :mock_exam_attempts, :section_index, :integer, default: 0, null: false
    add_column :mock_exam_attempts, :section_ends_at, :datetime
  end
end
