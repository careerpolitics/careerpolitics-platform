# A stage can be a period: applications open on … (an online form, whose event_date is the last date), exams from …
# to … (event_date is the last day). Single-day stages leave it empty, so existing stages keep their meaning.
class AddStartsOnToJobPostUpdates < ActiveRecord::Migration[8.0]
  def change
    add_column :job_post_updates, :starts_on, :date
  end
end
