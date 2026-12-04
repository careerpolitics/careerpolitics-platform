# When a stage became the post's current one: when it was added, or when its date was last set or changed.
# A text-only edit (title, note, link) doesn't make a stage current.
class AddCurrentSinceToJobPostUpdates < ActiveRecord::Migration[8.0]
  def up
    add_column :job_post_updates, :current_since, :datetime
    safety_assured { execute "UPDATE job_post_updates SET current_since = created_at WHERE current_since IS NULL" }
  end

  def down
    remove_column :job_post_updates, :current_since
  end
end
