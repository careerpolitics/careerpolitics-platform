# Tags for existing records: a job post gets the tag its category was followed through (the category goes away),
# a mock test its single tag (tag_id stays, in sync with the first tag). Tags that don't exist are skipped.
class BackfillTagsOfJobsAndMockExams < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  CATEGORY_TAGS = {
    "ssc" => "ssc", "banking" => "banking", "railway" => "railway", "upsc" => "upsc", "state_psc" => "psc",
    "police" => "police", "defence" => "defence", "teaching" => "teaching", "engineering" => "engineering",
    "medical" => "medical"
  }.freeze

  def up
    safety_assured do
      backfill_job_posts
      backfill_mock_exam_templates
    end
  end

  def down
    # Nothing to undo: the columns are removed by the previous migrations' rollback
  end

  private

  def backfill_job_posts
    CATEGORY_TAGS.each do |category, tag_name|
      tag_id = select_value("SELECT id FROM tags WHERE name = #{connection.quote(tag_name)}")
      next unless tag_id

      execute <<~SQL.squish
        INSERT INTO taggings (tag_id, taggable_id, taggable_type, context, created_at)
        SELECT #{tag_id.to_i}, j.id, 'JobPost', 'tags', NOW() FROM job_posts j
        WHERE j.category = #{connection.quote(category)}
          AND NOT EXISTS (SELECT 1 FROM taggings t WHERE t.taggable_type = 'JobPost' AND t.taggable_id = j.id
                          AND t.tag_id = #{tag_id.to_i} AND t.context = 'tags')
      SQL
      execute <<~SQL.squish
        UPDATE job_posts SET cached_tag_list = #{connection.quote(tag_name)},
                             tags_array = ARRAY[#{connection.quote(tag_name)}]::text[]
        WHERE category = #{connection.quote(category)} AND tags_array = '{}'
      SQL
    end
  end

  def backfill_mock_exam_templates
    execute <<~SQL.squish
      INSERT INTO taggings (tag_id, taggable_id, taggable_type, context, created_at)
      SELECT m.tag_id, m.id, 'MockExamTemplate', 'tags', NOW() FROM mock_exam_templates m
      WHERE m.tag_id IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM taggings t WHERE t.taggable_type = 'MockExamTemplate' AND t.taggable_id = m.id
                        AND t.tag_id = m.tag_id AND t.context = 'tags')
    SQL
    execute <<~SQL.squish
      UPDATE mock_exam_templates m SET cached_tag_list = t.name, tags_array = ARRAY[t.name]::text[]
      FROM tags t WHERE t.id = m.tag_id AND m.tags_array = '{}'
    SQL
  end
end
