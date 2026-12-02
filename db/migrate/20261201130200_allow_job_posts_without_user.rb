# Job posts stay when the account that suggested or created them is deleted (job pages, saved jobs, search)
class AllowJobPostsWithoutUser < ActiveRecord::Migration[8.0]
  def change
    change_column_null :job_posts, :user_id, true
  end
end
