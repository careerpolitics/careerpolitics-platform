require "csv"

module JobPosts
  # Job posts from a CSV file (Excel: "Save as CSV UTF-8"), checked before anything is saved, then upserted like the
  # import API (JobPosts::Upsert): new ones are pending in the review queue, ones already there (same source URL, or
  # same title + organisation + last date) are updated and keep their status.
  #
  # Dates: 2026-12-31 or 31/12/2026. Tags: up to 4 existing tags, separated by commas or semicolons, the primary first.
  class CsvImport
    HEADERS = %w[
      title organization_name post_type tags state department location deadline_at exam_date vacancies qualification
      apply_url notification_url official_website source_name source_url application_fee age_min age_max salary_min
      salary_max description
    ].freeze
    REQUIRED = %w[title organization_name].freeze
    DATE_COLUMNS = %w[deadline_at exam_date].freeze
    INTEGER_COLUMNS = %w[vacancies age_min age_max salary_min salary_max].freeze
    DATE_FORMATS = ["%Y-%m-%d", "%d/%m/%Y", "%d-%m-%Y", "%d.%m.%Y"].freeze
    MAX_ROWS = 500

    Row = Struct.new(:line, :attributes, :errors, :created, keyword_init: true) do
      def ok? = errors.empty?
    end

    def self.template_csv
      CSV.generate do |csv|
        csv << HEADERS
        csv << ["SSC CGL 2026 Online Form", "Staff Selection Commission", "online_form", "ssc, cgl", "All India",
                "", "", "2026-12-31", "", "17727", "Graduate", "https://ssc.gov.in/apply",
                "https://ssc.gov.in/notice-cgl-2026.pdf", "https://ssc.gov.in", "SSC", "https://ssc.gov.in/notice-cgl-2026.pdf",
                "₹100 (General / OBC), no fee for SC / ST / women", "18", "32", "", "", "Combined Graduate Level exam 2026."]
      end
    end

    attr_reader :rows, :error

    def initialize(csv_text, user:)
      @user = user
      @csv_text = csv_text.to_s.dup.force_encoding(Encoding::UTF_8).delete_prefix("﻿")
      @rows = []
      parse
    end

    def ok_rows = rows.select(&:ok?)
    def error_rows = rows.reject(&:ok?)

    # Saves the rows that passed; returns [created, updated] counts
    def save!
      created = updated = 0
      JobPost.transaction do
        ok_rows.each do |row|
          result = JobPosts::Upsert.call(row.attributes, user: @user)
          result.created ? created += 1 : updated += 1
        end
      end
      [created, updated]
    end

    private

    def parse
      table = CSV.parse(@csv_text, headers: true, header_converters: ->(header) { header.to_s.strip.downcase })
      missing = REQUIRED - table.headers.compact
      return @error = "Missing columns: #{missing.join(', ')}. Download the template for the expected columns." if missing.any?
      return @error = "At most #{MAX_ROWS} jobs per file." if table.size > MAX_ROWS
      return @error = "The file has no jobs." if table.size.zero?

      seen = {}
      table.each.with_index(2) do |record, line| # line 1 is the header
        @rows << check(record, line, seen)
      end
    rescue CSV::MalformedCSVError => e
      @error = "This isn't a readable CSV file (#{e.message})."
    end

    def check(record, line, seen)
      errors = []
      attributes = {}
      HEADERS.each do |column|
        value = record[column].to_s.strip
        next if value.empty?

        case column
        when "tags" then attributes["tag_list"] = tag_names(value)
        when *DATE_COLUMNS
          date = parse_date(value)
          date ? attributes[column] = date : errors << "#{column}: not a date (use 2026-12-31 or 31/12/2026)"
        when *INTEGER_COLUMNS
          value.match?(/\A\d+\z/) ? attributes[column] = value.to_i : errors << "#{column}: not a whole number"
        else attributes[column] = value
        end
      end
      REQUIRED.each { |column| errors << "#{column} is required" if attributes[column].blank? }

      if errors.empty?
        result = JobPosts::Upsert.build(attributes, user: @user)
        errors << "the same job is on line #{seen[result.fingerprint]}" if seen[result.fingerprint]
        seen[result.fingerprint] ||= line
        errors.concat(result.job_post.errors.full_messages) unless result.job_post.valid?
        created = result.created
      end
      Row.new(line: line, attributes: attributes, errors: errors, created: created)
    end

    def tag_names(value)
      value.split(/[,;]/).map { |name| name.strip.delete_prefix("#").downcase }.compact_blank.uniq
    end

    def parse_date(value)
      DATE_FORMATS.each do |format|
        return Date.strptime(value, format)
      rescue Date::Error
        next
      end
      nil
    end
  end
end
