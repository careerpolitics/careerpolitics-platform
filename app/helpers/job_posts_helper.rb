module JobPostsHelper
  REMOTE_LOCATION_REGEX = /(remote|work\s*from\s*home|wfh|telecommute)/i
  # Which date a stage form asks for, by kind (job_post_stage_date_label)
  JOB_POST_STAGE_DATE_KINDS = {
    "online_form" => "last_date", "admit_card" => "exam_date_admit_card", "exam" => "exam_date",
    "interview" => "event_date", "document_verification" => "event_date", "medical" => "event_date",
    "result" => "declared_on", "answer_key" => "declared_on", "final_result" => "declared_on"
  }.freeze

  def remote_job?(job_post)
    job_post.location.to_s.match?(REMOTE_LOCATION_REGEX)
  end

  def job_post_type_label(type)
    t("views.job_posts.types.#{type.presence || 'new_update'}", default: type.to_s.humanize)
  end

  def job_post_qualification_label(level)
    t("views.job_posts.qualifications.#{level}", default: level.to_s.humanize)
  end

  # Status chip: Open / Closes in N days / Closed / Exam 13 Dec / Result out
  def job_post_status_chip(job_post)
    tag.span(job_post_status_text(job_post), class: "job-chip job-chip--#{job_post.display_status.to_s.dasherize}")
  end

  # "Closes in 4 days", "Admit card · Exam 14 Dec", "Result out"…
  def job_post_status_text(job_post)
    status = job_post.display_status
    case status
           when :closed then t("views.job_posts.status.closed")
           when :closing_soon
             days = job_post.days_left
             if days.zero? then t("views.job_posts.status.closes_today")
             elsif days == 1 then t("views.job_posts.status.closes_tomorrow")
             else t("views.job_posts.status.closes_in", count: days)
             end
           when :open then t("views.job_posts.status.open")
           when :exam then job_post_exam_chip_text(job_post)
           when :awaiting then t("views.job_posts.status.result_awaited")
           when :tba then t("views.job_posts.status.date_tba", stage: job_post.current_update.display_title)
           when :stage then job_post_stage_text(job_post.current_update)
           else job_post.current_update ? "#{job_post.current_update.display_title} · #{t('views.job_posts.status.out')}" : t("views.job_posts.status.out")
           end
  end

  def job_post_exam_chip_text(job_post)
    date = job_post.current_update&.event_date || job_post.exam_date
    exam = t("views.job_posts.status.exam_on", date: l(date, format: :short))
    job_post.current_update&.kind == "admit_card" ? "#{t('views.job_posts.stages.admit_card')} · #{exam}" : exam
  end

  def job_post_stage_text(update)
    return t("views.job_posts.status.out") unless update

    update.event_date ? "#{update.display_title} · #{l(update.event_date, format: :short)}" : update.display_title
  end

  # The recruitment's timeline, in date order: the notice and the online form (from the post itself, unless a
  # stage covers them), then the stages. [{ title:, kind:, date:, url:, current:, upcoming: }]
  def job_post_timeline(job_post)
    updates = job_post.updates.to_a
    kinds = updates.map(&:kind)
    entries = []
    if kinds.exclude?("notification") && (job_post.published_at || job_post.notification_url.present?)
      entries << { title: t("views.job_posts.show.timeline_notice"), kind: "notification",
                   date: job_post.published_at&.to_date, url: job_post.notification_url.presence }
    end
    if job_post.online_form? && job_post.deadline_at && kinds.exclude?("online_form")
      entries << { title: t("views.job_posts.show.last_date"), kind: "online_form",
                   date: job_post.deadline_at.to_date, url: job_post.apply_link }
    end
    current = job_post.current_update
    entries += updates.map do |update|
      { title: update.display_title, kind: update.kind, date: update.event_date, url: update.url.presence,
        notes: update.notes.presence, update: update,
        mirror_url: (update.pdf_mirror.url if update.pdf_mirror.present?) }
    end
    entries.sort_by! { |entry| [entry[:date] ? 0 : 1, entry[:date] || Date.new(9999)] }
    current_entry = current ? entries.find { |entry| entry[:update] == current } : entries.find { |entry| entry[:kind] == "online_form" } || entries.last
    entries.each do |entry|
      entry[:current] = entry.equal?(current_entry)
      entry[:upcoming] = !entry[:current] && entry[:date].present? && entry[:date] > Time.zone.today
    end
  end

  def job_post_stage_label(kind)
    t("views.job_posts.stages.#{kind}", default: kind.to_s.humanize)
  end

  # The label of a stage's date field: the date that matters for that kind (admin stage form)
  def job_post_stage_date_label(kind)
    t("views.job_posts.stage_date_labels.#{JOB_POST_STAGE_DATE_KINDS.fetch(kind.to_s, "other")}")
  end

  # Every kind's date label, for the stage form's script (the label follows the chosen kind)
  def job_post_stage_date_labels
    JobPostUpdate::KINDS.index_with { |kind| job_post_stage_date_label(kind) }
  end

  # A stage's note as simple Markdown: bold, italics, strikethrough, links, lists and line breaks. Raw HTML, images and
  # headings are dropped, links open in a new tab and only http(s) / mailto links are kept.
  def job_post_note_html(text)
    return if text.blank?

    renderer = Redcarpet::Render::HTML.new(filter_html: true, no_images: true, no_styles: true, safe_links_only: true,
                                           hard_wrap: true, link_attributes: { rel: "noopener nofollow", target: "_blank" })
    html = Redcarpet::Markdown.new(renderer, autolink: true, no_intra_emphasis: true, strikethrough: true, lax_spacing: true)
      .render(text.to_s)
    sanitize(html, tags: %w[p br strong em del a ul ol li], attributes: %w[href rel target])
  end

  # "Updated 2 days ago: admit card" when the current stage changed recently, else "Posted 3 days ago"
  def job_post_freshness(job_post)
    if (updated_at = job_post.recently_updated_at)
      t("views.job_posts.card.updated_ago", time: time_ago_in_words(updated_at),
                                            stage: job_post.current_update.display_title.downcase_first)
    elsif job_post.published_at
      t("views.job_posts.card.posted_ago", time: time_ago_in_words(job_post.published_at))
    end
  end

  def job_post_pdf_link?(url)
    url.to_s.split("?").first.to_s.downcase.end_with?(".pdf")
  end

  # The listing URL with [changes] applied to the current filters (nil removes a filter)
  def job_posts_filter_path(filters, changes = {})
    query = filters.merge(changes).compact_blank
    query.delete(:page)
    job_posts_path(query)
  end

  def job_post_salary(job_post)
    if job_post.salary_min.present? && job_post.salary_max.present?
      "₹#{number_with_delimiter(job_post.salary_min, delimiter: ',')} – ₹#{number_with_delimiter(job_post.salary_max, delimiter: ',')}"
    elsif job_post.salary_min.present?
      "₹#{number_with_delimiter(job_post.salary_min, delimiter: ',')}"
    else
      job_post.salary_range.presence
    end
  end

  def job_post_age(job_post)
    return if job_post.age_min.blank? && job_post.age_max.blank?

    t("views.job_posts.show.age_range", min: job_post.age_min || "–", max: job_post.age_max || "–")
  end

  def job_post_qualification(job_post)
    levels = job_post.qualification_levels.map { |level| job_post_qualification_label(level) }
    levels.any? ? levels.join(", ") : job_post.qualification.to_s.truncate(60).presence
  end

  def job_post_schema_description(job_post)
    article_description = job_post.article_path && Article.published.from_subforem.find_by(path: job_post.article_path)&.description
    article_description.presence || job_post.description.presence || job_post.title
  end

  # Google for Jobs: on job pages of online forms only (results and admit cards aren't job offers)
  def job_posting_schema(job_post)
    schema = {
      "@context" => "https://schema.org",
      "@type" => "JobPosting",
      "title" => job_post.title,
      "description" => job_post_schema_description(job_post),
      "url" => URL.url(job_post.path),
      "datePosted" => (job_post.published_at || job_post.created_at).iso8601,
      "validThrough" => job_post.deadline_at&.end_of_day&.iso8601,
      "hiringOrganization" => {
        "@type" => "Organization",
        "name" => job_post.organization_name.presence || Settings::Community.community_name,
        "sameAs" => job_post.official_website.presence
      }.compact,
      "employmentType" => job_post.employment_type_schema_value,
      "totalJobOpenings" => job_post.vacancies,
      "directApply" => false,
      "identifier" => { "@type" => "PropertyValue", "name" => Settings::Community.community_name, "value" => job_post.slug }
    }

    if job_post.salary_min.present?
      schema["baseSalary"] = {
        "@type" => "MonetaryAmount",
        "currency" => "INR",
        "value" => {
          "@type" => "QuantitativeValue",
          "minValue" => job_post.salary_min,
          "maxValue" => job_post.salary_max || job_post.salary_min,
          "unitText" => "MONTH"
        }
      }
    end

    if remote_job?(job_post)
      schema["jobLocationType"] = "TELECOMMUTE"
      schema["applicantLocationRequirements"] = { "@type" => "Country", "name" => "India" }
    else
      schema["jobLocation"] = {
        "@type" => "Place",
        "address" => {
          "@type" => "PostalAddress",
          "addressLocality" => job_post.location.presence,
          "addressRegion" => job_post.state.presence&.then { |state| state == "All India" ? nil : state },
          "addressCountry" => "IN"
        }.compact
      }
    end

    schema.compact
  end

  # The listing as an ItemList (no JobPosting on list pages, per Google's rules)
  def job_posts_item_list_schema(job_posts)
    {
      "@context" => "https://schema.org",
      "@type" => "ItemList",
      "itemListElement" => job_posts.each_with_index.map do |job_post, index|
        { "@type" => "ListItem", "position" => index + 1, "url" => URL.url(job_post.path), "name" => job_post.title }
      end
    }
  end
end
