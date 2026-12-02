class ValidateJobPostUpdatesForeignKey < ActiveRecord::Migration[8.0]
  def change
    validate_foreign_key :job_post_updates, :job_posts
  end
end
