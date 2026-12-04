# Job posts and mock tests get up to 4 tags, like posts (acts_as_taggable_on caches them in cached_tag_list and
# Taggable mirrors them in tags_array), and keep the URLs an admin changed away from (they redirect to the current one)
class AddTagsAndPreviousSlugsToJobsAndMockExams < ActiveRecord::Migration[8.0]
  def change
    %i[job_posts mock_exam_templates].each do |table|
      add_column table, :cached_tag_list, :string
      add_column table, :tags_array, :text, array: true, default: [], null: false
      add_column table, :previous_slugs, :text, array: true, default: [], null: false
    end
  end
end
