# A mock test a user bookmarked (the bookmark on the test card or page): listed under "Mock tests" in the Reading
# List. A bookmark only: it sends no notifications.
class SavedMockExam < ApplicationRecord
  belongs_to :user
  belongs_to :mock_exam_template

  validates :mock_exam_template_id, uniqueness: { scope: :user_id }
end
