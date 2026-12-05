# The jobs list with its tabs, filters and sections (JobPosts::ListingQuery), shared by the web page
# (JobPostsController#index) and the Android app's native list (Api::App::JobsController), so both always show the
# same jobs.
module JobPostsListing
  extend ActiveSupport::Concern

  PER_PAGE = 20

  private

  def load_job_listing
    @filters = JobPosts::ListingQuery.filters_from(params)
    # "For you": jobs in the tags the person follows (never edge-cached, so a per-person list is safe)
    @followed_tag_names = current_user ? current_user.cached_followed_tag_names : []
    @job_posts = JobPosts::ListingQuery.call(@filters, followed_tag_names: @followed_tag_names).page(params[:page]).per(PER_PAGE)
    tab_base = JobPosts::ListingQuery.call(@filters, ignore_type: true, followed_tag_names: @followed_tag_names)
    @type_counts = tab_base.reorder(nil).group(:post_type).count
    @type_counts_total = @type_counts.values.sum
    @featured_job_posts = filters_applied? ? JobPost.none : JobPost.featured
    @closing_soon = JobPost.closing_soon.reorder(:deadline_at).limit(5)
    @saved_ids = saved_ids_for(@job_posts + @featured_job_posts)
    # The list filtered by a tag offers "Get alerts for #tag" (follow + job pushes in one tap)
    @filter_tag = Tag.find_by(name: @filters[:tag]) if @filters[:tag]
    @for_you_count = for_you_count
    @all_count = @filters[:filter] ? JobPosts::ListingQuery.call(@filters.except(:filter), ignore_type: true).reorder(nil).count : @type_counts_total
    @tag_options = tags_in_use
    @job_alerts_on = job_alerts_on?
  end

  def filters_applied?
    @filters.except(:closed).any? || params[:page].to_i > 1
  end

  def saved_ids_for(job_posts)
    return Set.new unless current_user

    current_user.saved_jobs.where(job_post_id: job_posts.map(&:id)).pluck(:job_post_id).to_set
  end

  def for_you_count
    return 0 if @followed_tag_names.empty?

    JobPosts::ListingQuery.call(@filters.except(:type).merge(filter: "following"), followed_tag_names: @followed_tag_names).reorder(nil).count
  end

  # The tags of open jobs, the most used first (the sidebar's tag filter)
  def tags_in_use
    names = job_tag_counts.first(40).map(&:first)
    names << @filters[:tag] if @filters[:tag] && names.exclude?(@filters[:tag])
    names
  end

  # [[tag name, open jobs], …], the most used first
  def job_tag_counts
    JobPost.available.pluck(:tags_array).flatten.tally.sort_by { |name, count| [-count, name] }
  end

  def job_alerts_on?
    current_user&.notification_setting&.mobile_job_notifications || false
  end
end
