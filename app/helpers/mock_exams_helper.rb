module MockExamsHelper
  # "+2 / −0.5"
  def mock_exam_marking(template)
    plus = number_with_precision(template.marks_per_correct, precision: 2, strip_insignificant_zeros: true)
    minus = number_with_precision(template.negative_marks_per_wrong, precision: 2, strip_insignificant_zeros: true)
    "+#{plus} / −#{minus}"
  end

  def mock_exam_duration(template)
    t("views.mock_exams.minutes", count: template.total_duration.in_minutes.round)
  end

  def mock_exam_logo_text(template)
    (template.tag&.name.presence || template.title).to_s.scan(/[[:alnum:]]+/).first.to_s.first(4).upcase
  end

  def mock_exams_filter_path(filters, changes = {})
    mock_exams_path(filters.merge(changes).compact_blank)
  end

  def mock_exam_difficulty_label(level)
    t("views.mock_exams.difficulty.#{level}", default: level.to_s.humanize)
  end

  # "English, Hindi" when the published questions can be switched to Hindi, else "English"
  def mock_exam_languages(hindi)
    t(hindi ? "views.mock_exams.languages.english_hindi" : "views.mock_exams.languages.english")
  end

  # Questions people ask before starting, answered from the test's own settings (also as FAQPage data)
  def mock_exam_faq(template)
    negative = template.negative_marks_per_wrong.to_f.positive?
    [
      [t("views.mock_exams.faq.negative_q"),
       negative ? t("views.mock_exams.faq.negative_yes", marking: mock_exam_marking(template)) : t("views.mock_exams.faq.negative_no")],
      [t("views.mock_exams.faq.pause_q"), t("views.mock_exams.faq.pause_a")],
      [t("views.mock_exams.faq.timing_q"),
       template.sectional_timing? ? t("views.mock_exams.faq.timing_sections") : t("views.mock_exams.faq.timing_one", duration: mock_exam_duration(template))],
      [t("views.mock_exams.faq.hindi_q"), t("views.mock_exams.faq.hindi_a")],
    ]
  end

  def mock_exam_schema(template)
    {
      "@context" => "https://schema.org",
      "@type" => "Quiz",
      "name" => template.title,
      "description" => strip_tags(template.description.to_s).squish.presence,
      "url" => URL.url(mock_exam_path(template.slug)),
      "inLanguage" => %w[en hi],
      "timeRequired" => "PT#{template.total_duration.in_minutes.round}M",
      "about" => template.tag ? { "@type" => "Thing", "name" => template.tag.name } : nil,
      "provider" => { "@type" => "Organization", "name" => Settings::Community.community_name, "url" => URL.url }
    }.compact
  end

  def mock_exam_faq_schema(template)
    {
      "@context" => "https://schema.org",
      "@type" => "FAQPage",
      "mainEntity" => mock_exam_faq(template).map do |question, answer|
        { "@type" => "Question", "name" => question, "acceptedAnswer" => { "@type" => "Answer", "text" => answer } }
      end
    }
  end
end
