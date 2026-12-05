# The web list's job card (job_posts/_job_card) as data; texts are the card's own, so the app and the site match
json.id job_post.id
json.path job_post.path
json.title job_post.title
json.organization job_post.organization_name.presence
json.logo_text (job_post.organization_name.presence || job_post.title).to_s.scan(/\b[[:alnum:]]/).first(4).join.upcase
json.status do
  json.text job_post_status_text(job_post)
  # closed, closing-soon, open, exam, awaiting, tba, out, stage (the site's job-chip--… colours)
  json.kind job_post.display_status.to_s.dasherize
end
json.new job_post.new? && !job_post.closed?
json.closed job_post.closed?
json.meta(
  [
    ("#{number_with_delimiter(job_post.vacancies, delimiter: ',')} #{t('views.job_posts.index.posts')}" if job_post.vacancies.present?),
    job_post_qualification(job_post).presence,
    if job_post.online_form? && job_post.deadline_at
      "#{t('views.job_posts.index.last_date')} #{l(job_post.deadline_at.to_date, format: :short)}"
    elsif job_post.exam_date
      "#{t('views.job_posts.index.exam')} #{l(job_post.exam_date, format: :short)}"
    end,
    (job_post.state if job_post.state.present? && job_post.state != "All India"),
  ].compact,
)
json.last_date job_post.deadline_at&.to_date&.iso8601
json.days_left job_post.days_left
json.exam_date job_post.exam_date&.iso8601
if (stage = job_post.current_update)
  json.stage do
    json.title stage.display_title
    json.dates stage.dates_text(format: :short)
  end
else
  json.stage nil
end
json.freshness job_post_freshness(job_post)
json.tags job_post.tag_names
json.saved saved
