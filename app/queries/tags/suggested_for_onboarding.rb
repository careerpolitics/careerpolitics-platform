module Tags
  class SuggestedForOnboarding
    MAX = 45
    # The exams people prepare for (the tags of open jobs and published mock tests) come first, so "For you", job
    # and mock test alerts and the digests work from the first day
    EXAM_TAGS = 15

    def self.call(...)
      new(...).call
    end

    def initialize(...); end

    def call
      base = suggested_tags.count >= MAX ? suggested_tags : Tag.where(suggested_for_onboarding_or_supported)
      exams = exam_tag_names
      return base.order("hotness_score DESC").limit(MAX) if exams.empty?

      base.or(Tag.where(name: exams))
        .reorder(Arel.sql(Tag.sanitize_sql_array(["CASE WHEN tags.name IN (?) THEN 0 ELSE 1 END", exams])),
                 hotness_score: :desc)
        .limit(MAX)
    end

    private

    def suggested_tags
      @suggested_tags ||= Tag.suggested_for_onboarding
    end

    def suggested_for_onboarding_or_supported
      builder = Tag.arel_table
      supported = builder[:supported].eq(true)
      suggested = builder[:suggested].eq(true)
      suggested.or(supported)
    end

    # The most used tags of open jobs and published mock tests
    def exam_tag_names
      names = JobPost.available.pluck(:tags_array).flatten + MockExamTemplate.active_published.pluck(:tags_array).flatten
      names.tally.sort_by { |name, count| [-count, name] }.first(EXAM_TAGS).map(&:first)
    end
  end
end
