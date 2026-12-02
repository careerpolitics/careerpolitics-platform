require "csv"

module MockExams
  # Questions from a CSV file (Excel: "Save as CSV UTF-8"), checked before anything is saved; the rows that pass
  # become a new, unpublished set to review and publish like an AI-generated one.
  #
  # Columns: section, question, question_hi, a, b, c, d, answer, explanation, explanation_hi, topics, difficulty
  class QuestionImport
    HEADERS = %w[section question question_hi a b c d answer explanation explanation_hi topics difficulty].freeze
    MAX_ROWS = 500
    Row = Struct.new(:line, :attributes, :errors, keyword_init: true) do
      def ok? = errors.empty?
    end

    def self.template_csv
      CSV.generate do |csv|
        csv << HEADERS
        csv << ["Quantitative Aptitude", "A shopkeeper marks an item 40% above cost and gives a 15% discount. What is the profit?",
                "", "19%", "21%", "25%", "17%", "A", "CP 100, MP 140, SP 119: profit 19%.", "", "Profit & loss; Discount",
                "medium"]
      end
    end

    attr_reader :rows, :error

    def initialize(template, csv_text)
      @template = template
      @csv_text = csv_text.to_s.dup.force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF")
      @rows = []
      parse
    end

    def ok_rows = rows.select(&:ok?)
    def error_rows = rows.reject(&:ok?)

    # Saves the rows that passed as a new set; returns the set number (nil when there's nothing to save)
    def save!
      return if ok_rows.empty?

      set_number = @template.pool_questions.maximum(:pool_set).to_i + 1
      MockExamQuestion.transaction do
        ordered = ok_rows.sort_by { |row| [@template.section_index_for(row.attributes[:section_name]) || 999, row.line] }
        ordered.each.with_index(1) do |row, position|
          @template.mock_exam_questions.create!(row.attributes.merge(pool_set: set_number, position: position,
                                                                     set_published: false))
        end
      end
      set_number
    end

    private

    def parse
      table = CSV.parse(@csv_text, headers: true, header_converters: ->(header) { header.to_s.strip.downcase })
      missing = %w[section question a b c d answer] - table.headers.compact
      return @error = "Missing columns: #{missing.join(', ')}. Download the template for the expected columns." if missing.any?
      return @error = "At most #{MAX_ROWS} questions per file." if table.size > MAX_ROWS

      seen = {}
      table.each.with_index(2) do |record, line| # line 1 is the header
        next if record.fields.all?(&:blank?)

        @rows << build_row(record, line, seen)
      end
      @error = "The file has no questions." if @rows.empty?
    rescue CSV::MalformedCSVError => e
      @error = "Couldn't read the file as CSV (#{e.message})."
    end

    def build_row(record, line, seen)
      value = ->(key) { record[key].to_s.strip }
      section = value.call("section")
      question = value.call("question")
      options = %w[a b c d].map { |key| value.call(key) }
      answer = value.call("answer").upcase
      difficulty = value.call("difficulty").downcase.presence || "medium"
      errors = []

      errors << "Section \"#{section}\" isn't one of this test's sections" unless @template.section_index_for(section)
      errors << "Question is empty" if question.blank?
      options.each_with_index { |text, i| errors << "Option #{%w[A B C D][i]} is empty" if text.blank? }
      errors << "Answer \"#{answer}\" isn't A, B, C or D" unless %w[A B C D].include?(answer)
      errors << "Difficulty \"#{difficulty}\" isn't easy, medium or hard" unless MockExamQuestion.difficulties.key?(difficulty)
      if question.present?
        key = normalize(question)
        if (earlier = seen[key])
          errors << "Same question as row #{earlier}"
        elsif (existing = existing_questions[key])
          errors << "Same as a question in #{@template.set_label(existing)}"
        end
        seen[key] ||= line
      end

      Row.new(line: line, errors: errors, attributes: {
        section_name: section,
        question_text: question,
        text_hi: value.call("question_hi").presence,
        options: options.each_with_index.map { |text, i| { "key" => %w[A B C D][i], "text" => text } },
        correct_option_key: answer,
        explanation: value.call("explanation").presence,
        explanation_hi: value.call("explanation_hi").presence,
        topic_tags: value.call("topics").split(/[;,]/).map(&:strip).compact_blank,
        difficulty: difficulty,
        question_type: question_type_for(section),
        ai_generation_metadata: { "source" => "csv_import" }
      })
    end

    # Normalised question text => its set, for the duplicate check
    def existing_questions
      @existing_questions ||= @template.pool_questions.pluck(:question_text, :pool_set)
        .to_h { |text, set| [normalize(text), set] }
    end

    def normalize(text)
      text.to_s.downcase.gsub(/[^[:alnum:]]+/, " ").squish
    end

    def question_type_for(section)
      index = @template.section_index_for(section)
      type = index && Array(@template.sections_config)[index]["type"]
      MockExamQuestion.question_types.key?(type) ? type : "knowledge"
    end
  end
end
