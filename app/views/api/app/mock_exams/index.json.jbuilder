# The web mock tests list (mock_exams/index.html.erb) as data: tabs, running tests, the alerts box, cards, free tests
json.version Api::App::BaseController::VERSION
json.signed_in user_signed_in?
# For the site's own POSTs (bookmark, alerts): same-origin only, like the token in every page's <head>
json.csrf_token form_authenticity_token if user_signed_in?
json.filters @filters.merge(tab: @tab)
# The filter sheet's choices (the web list's sidebar form); "Not taken yet" only signed in
json.filter_options do
  json.tags @filter_tags.map(&:name)
  json.difficulties MockExamTemplate.difficulty_levels.keys do |level|
    json.value level
    json.label mock_exam_difficulty_label(level)
  end
  json.fresh user_signed_in?
end

json.tabs(MockExamsListing::TABS.reject { |tab| tab != "all" && @tab_counts[tab].zero? && @tab != tab }) do |tab|
  json.key tab
  json.label t("views.mock_exams.index.tabs.#{tab}")
  json.count tab == "for_you" ? nil : @tab_counts[tab]
  json.selected @tab == tab
end

# Signed in: free tests left today and the CP++ link (nil with CP++, or signed out)
if @attempts_left.nil?
  json.free_tests nil
else
  json.free_tests do
    json.left @attempts_left
    json.text t("views.mock_exams.free_left", count: @attempts_left)
    json.upgrade_text t("views.mock_exams.unlimited_cta")
    json.upgrade_path new_subscription_path
  end
end

# Tests in progress: resume where you were (the timer keeps running; the app counts down from expires_at)
json.resume @resume do |(attempt, answered)|
  json.path mock_exam_attempt_path(mock_exam_slug: attempt.mock_exam_template.slug, id: attempt.id)
  json.title t("views.mock_exams.index.resume", title: attempt.mock_exam_template.title)
  json.logo_text mock_exam_logo_text(attempt.mock_exam_template)
  json.hint t("views.mock_exams.index.resume_hint", answered: answered, total: attempt.total_questions)
  json.expires_at attempt.expires_at.iso8601
end

if @filter_tag
  following = user_signed_in? && current_user.following?(@filter_tag)
  json.alerts do
    json.tag @filter_tag.name
    json.kind "mock_tests"
    json.on following && @mock_alerts_on
    json.text t(following && @mock_alerts_on ? "views.job_posts.alerts.on.mock_tests" : "views.job_posts.alerts.hint.mock_tests", tag: @filter_tag.name)
    json.button t(following ? "views.job_posts.alerts.turn_on" : "views.job_posts.alerts.get", tag: @filter_tag.name)
  end
else
  json.alerts nil
end
json.hint(@tab == "for_you" && !@filter_tag ? t("views.mock_exams.index.for_you_hint") : nil)

json.section_title t("views.mock_exams.index.tabs.#{@tab}")
json.total_count @templates.total_count
json.total_text t("views.mock_exams.index.count", count: @templates.total_count)

running_by_template = @running.index_by(&:mock_exam_template_id)
json.tests @templates do |template|
  best = @bests[template.id]
  running = running_by_template[template.id]
  json.id template.id
  json.path mock_exam_path(template.slug)
  json.title template.title
  json.logo_text mock_exam_logo_text(template)
  json.meta [t("views.mock_exams.questions", count: template.total_questions), mock_exam_duration(template),
             mock_exam_marking(template), mock_exam_difficulty_label(template.difficulty_level)]
  if running
    json.running do
      json.path mock_exam_attempt_path(mock_exam_slug: template.slug, id: running.id)
      json.text t("views.mock_exams.index.in_progress")
      json.expires_at running.expires_at.iso8601
    end
  else
    json.running nil
  end
  json.best(best && t("views.mock_exams.index.best",
                      score: number_with_precision(best.total_score, precision: 2, strip_insignificant_zeros: true),
                      max: number_with_precision(best.max_possible_score, precision: 2, strip_insignificant_zeros: true)))
  json.tag template.tag&.name
  json.tags template.tag_names
  json.languages mock_exam_languages(@hindi_template_ids.include?(template.id))
  json.hindi @hindi_template_ids.include?(template.id)
  sets_count = @published_counts[template.id].to_i
  taken = template.mock_exam_template_stat&.total_attempts.to_i
  json.sets_count sets_count
  json.sets_text [t("views.mock_exams.index.sets", count: sets_count),
                  (t("views.mock_exams.index.taken", count: taken) if taken.positive?)].compact.join(" · ")
  json.saved @saved_template_ids.include?(template.id)
end
json.next_cursor @templates.next_page&.to_s

if @templates.empty?
  json.empty do
    json.text @tab == "for_you" ? t("views.mock_exams.index.empty_for_you") : t("views.mock_exams.index.empty")
    json.see_all t("views.mock_exams.index.see_all")
  end
end
