# Mock tests a user bookmarked: the Reading List's "Mock tests" tab. A bookmark only (no notifications).
class CreateSavedMockExams < ActiveRecord::Migration[8.0]
  def change
    create_table :saved_mock_exams do |t|
      t.bigint :user_id, null: false
      t.bigint :mock_exam_template_id, null: false

      t.timestamps
    end

    add_index :saved_mock_exams, %i[user_id mock_exam_template_id], unique: true
    add_index :saved_mock_exams, :mock_exam_template_id
    add_foreign_key :saved_mock_exams, :users, on_delete: :cascade, validate: false
    add_foreign_key :saved_mock_exams, :mock_exam_templates, on_delete: :cascade, validate: false
  end
end
