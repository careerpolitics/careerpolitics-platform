class ValidateSavedJobsForeignKeys < ActiveRecord::Migration[8.0]
  def change
    validate_foreign_key :saved_jobs, :users
    validate_foreign_key :saved_jobs, :job_posts
  end
end
