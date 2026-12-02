module MockExams
  # Picks the questions for a new attempt: a published set (the one asked for, or one the person hasn't taken
  # yet), in section order. The questions themselves are used (the bank); the attempt's responses keep the order.
  class AssembleExamService
    def initialize(template, user, pool_set: nil)
      @template = template
      @user = user
      @pool_set = pool_set
    end

    def call
      source_questions = if @pool_set
                           select_from_set
                         else
                           select_random
                         end

      return nil unless source_questions

      order_by_section(source_questions)
    end

    attr_reader :pool_set
    private

    def select_from_set
      questions = @template.set_questions(@pool_set).where(set_published: true).to_a
      return nil if questions.empty?
      MockExamQuestion.where(id: questions.map(&:id)).update_all("times_served = times_served + 1") # rubocop:disable Rails/SkipsModelValidations
      questions
    end

    def select_random
      published = @template.published_sets.keys
      return nil if published.empty?

      # Prefer sets the user hasn't attempted; fall back to any published set
      attempted_sets = @user.mock_exam_attempts
                            .for_template(@template)
                            .where.not(pool_set: nil)
                            .pluck(:pool_set).uniq
      unattempted = published - attempted_sets
      chosen_set = unattempted.any? ? unattempted.sample : published.sample

      @pool_set = chosen_set
      select_from_set
    end

    def order_by_section(questions)
      section_order = @template.sections_config.map { |s| s["name"] }
      questions.sort_by do |q|
        [section_order.index(q.section_name) || 999, q.position || 0]
      end
    end

    def section_counts
      @section_counts ||= @template.sections_config.each_with_object({}) do |section, hash|
        hash[section["name"]] = section["count"]
      end
    end
  end
end
