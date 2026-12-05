# The web jobs list (job_posts/index.html.erb) as data: tabs, sections, the alerts box, cards and the next page
json.version Api::App::BaseController::VERSION
json.signed_in user_signed_in?
# For the site's own POSTs (save, alerts): same-origin only, like the token in every page's <head>
json.csrf_token form_authenticity_token if user_signed_in?
json.filters @filters

json.tabs do
  if @followed_tag_names.any?
    json.child! do
      json.key "for_you"
      json.label t("views.job_posts.index.for_you")
      json.count @for_you_count
      json.params({ filter: "following", type: nil })
      json.selected @filters[:filter] == "following" && @filters[:type].blank?
    end
  end
  json.child! do
    json.key "all"
    json.label t("views.job_posts.index.all")
    json.count @all_count
    json.params({ filter: nil, type: nil })
    json.selected @filters[:type].blank? && @filters[:filter].blank?
  end
  JobPost::POST_TYPES.each_value do |type|
    count = @type_counts[type].to_i
    next if count.zero? && @filters[:type] != type

    json.child! do
      json.key type
      json.label job_post_type_label(type)
      json.count count
      json.params({ type: type })
      json.selected @filters[:type] == type
    end
  end
end

json.section_title @filters[:type].present? ? job_post_type_label(@filters[:type]) : t("views.job_posts.index.latest")
json.total_count @job_posts.total_count
json.total_text t("views.job_posts.index.results", count: @job_posts.total_count)

json.featured @featured_job_posts do |job_post|
  json.partial! "api/app/jobs/job", job_post: job_post, saved: @saved_ids.include?(job_post.id)
end

# The sidebar's "Closing soon" (the first page only)
json.closing_soon(params[:page].to_i > 1 ? [] : @closing_soon) do |job_post|
  json.path job_post.path
  json.title job_post.title
  json.days_left job_post.days_left
  json.days_text t("views.job_posts.index.days_short", count: job_post.days_left)
end

# "Get alerts for #tag" (follow + job pushes in one tap), for a list filtered by a tag
if @filter_tag
  following = user_signed_in? && current_user.following?(@filter_tag)
  json.alerts do
    json.tag @filter_tag.name
    json.kind "jobs"
    json.on following && @job_alerts_on
    json.text t(following && @job_alerts_on ? "views.job_posts.alerts.on.jobs" : "views.job_posts.alerts.hint.jobs", tag: @filter_tag.name)
    json.button t(following ? "views.job_posts.alerts.turn_on" : "views.job_posts.alerts.get", tag: @filter_tag.name)
  end
else
  json.alerts nil
end

json.jobs @job_posts do |job_post|
  json.partial! "api/app/jobs/job", job_post: job_post, saved: @saved_ids.include?(job_post.id)
end
json.next_cursor @job_posts.next_page&.to_s

if @job_posts.empty?
  json.empty do
    json.title t("views.job_posts.index.empty_title")
    json.text t(@filters[:filter] ? "views.job_posts.index.empty_for_you" : "views.job_posts.index.empty_text")
  end
end
