# A job post a user saved (the bookmark on the job card or page): a bookmark, like saving a post. It lists the job
# in the Reading List and powers the "Saved" filter; it sends no notifications (follow the job's tags for alerts).
class SavedJob < ApplicationRecord
  belongs_to :user
  belongs_to :job_post

  validates :job_post_id, uniqueness: { scope: :user_id }
end
