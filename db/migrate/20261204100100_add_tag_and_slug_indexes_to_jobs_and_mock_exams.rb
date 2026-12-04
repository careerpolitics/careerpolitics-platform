class AddTagAndSlugIndexesToJobsAndMockExams < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    %i[job_posts mock_exam_templates].each do |table|
      add_index table, :tags_array, using: :gin, algorithm: :concurrently
      add_index table, :previous_slugs, using: :gin, algorithm: :concurrently
    end
  end
end
