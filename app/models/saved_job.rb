# A job post a user saved (Save on the job card or page): the "Saved" filter, later deadline reminders.
class SavedJob < ApplicationRecord
  belongs_to :user
  belongs_to :job_post

  validates :job_post_id, uniqueness: { scope: :user_id }
end
