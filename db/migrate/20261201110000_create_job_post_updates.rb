# A recruitment's stages after the first notice: admit card, exam, answer key, result, interview, document
# verification, medical, final result... One job page per recruitment shows them as a timeline.
class CreateJobPostUpdates < ActiveRecord::Migration[8.0]
  def change
    create_table :job_post_updates do |t|
      t.bigint :job_post_id, null: false
      t.string :kind, null: false # JobPostUpdate::KINDS
      t.string :title
      t.date :event_date # the date that matters: last date, exam date, result date
      t.string :url # official page or PDF
      t.text :notes
      t.integer :position, null: false, default: 0

      t.timestamps
    end

    add_index :job_post_updates, %i[job_post_id event_date position], name: "index_job_post_updates_timeline"
    add_foreign_key :job_post_updates, :job_posts, on_delete: :cascade, validate: false
  end
end
