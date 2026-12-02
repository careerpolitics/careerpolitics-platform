# Fills the new columns for existing data:
# - response position = the position of the attempt's own copy of the question (copies were numbered 1..N)
# - ranked = each person's first attempt of each set
# - tag from the old exam category, where that tag exists (the category is replaced by the tag)
class BackfillMockExamBankColumns < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  CATEGORY_TAGS = { 0 => "upsc", 1 => "upsc", 2 => "upsc", 3 => "ssc", 4 => "ssc", 5 => "banking", 6 => "psc",
                    7 => "currentaffairs" }.freeze

  def up
    safety_assured { backfill }
  end

  def down
    # Nothing to undo: the columns are removed by the previous migration's rollback
  end

  private

  def backfill
    execute <<~SQL.squish
      UPDATE mock_exam_responses r SET position = q.position
      FROM mock_exam_questions q
      WHERE q.id = r.mock_exam_question_id AND r.position IS NULL
    SQL

    execute <<~SQL.squish
      UPDATE mock_exam_attempts a SET ranked = TRUE
      FROM (
        SELECT DISTINCT ON (user_id, mock_exam_template_id, pool_set) id
        FROM mock_exam_attempts
        ORDER BY user_id, mock_exam_template_id, pool_set, started_at, id
      ) firsts
      WHERE a.id = firsts.id
    SQL

    CATEGORY_TAGS.each do |category, tag_name|
      execute <<~SQL.squish
        UPDATE mock_exam_templates t SET tag_id = tags.id
        FROM tags
        WHERE t.tag_id IS NULL AND t.exam_category = #{category.to_i} AND tags.name = #{connection.quote(tag_name)}
      SQL
    end
  end
end
