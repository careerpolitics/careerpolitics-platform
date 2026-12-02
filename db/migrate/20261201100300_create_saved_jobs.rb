# Jobs a user saved ("Save" on the job card / page): a "Saved" filter, and later deadline reminders.
class CreateSavedJobs < ActiveRecord::Migration[8.0]
  def change
    create_table :saved_jobs do |t|
      t.bigint :user_id, null: false
      t.bigint :job_post_id, null: false

      t.timestamps
    end

    add_index :saved_jobs, %i[user_id job_post_id], unique: true
    add_index :saved_jobs, :job_post_id
    add_foreign_key :saved_jobs, :users, on_delete: :cascade, validate: false
    add_foreign_key :saved_jobs, :job_posts, on_delete: :cascade, validate: false
  end
end
