class ValidateSavedMockExamsForeignKeys < ActiveRecord::Migration[8.0]
  def change
    validate_foreign_key :saved_mock_exams, :users
    validate_foreign_key :saved_mock_exams, :mock_exam_templates
  end
end
