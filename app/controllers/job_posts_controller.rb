class JobPostsController < ApplicationController
  include JobPostsHelper

  PER_PAGE = 20

  before_action :authenticate_user!, except: %i[index show]
  before_action :set_job_post, only: %i[show edit update save]
  after_action :verify_authorized, except: %i[index show saved] # saved: only the signed-in person's own list

  # One list with type tabs and filters (JobPosts::ListingQuery), all in the URL
  def index
    @filters = JobPosts::ListingQuery.filters_from(params)
    # "For you": jobs in the tags the person follows (this page isn't edge-cached, so a per-person list is safe)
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

  # Draft, pending and scheduled posts only for their author and admins; closed ones stay reachable
  def show
    unless @job_post.status_published? || @job_post.status_expired? || @job_post.status_archived? || can_manage?(@job_post)
      raise ActiveRecord::RecordNotFound
    end

    @related_job_posts = @job_post.related_jobs
    @saved_ids = saved_ids_for([@job_post] + @related_job_posts.to_a)
    # Practice for this exam: mock tests sharing any of the job's tags
    @mock_exams = @job_post.related_mock_exams
    @job_alerts_on = job_alerts_on?
  end

  def new
    @job_post = JobPost.new
    authorize @job_post
  end

  # Suggestions from users: reviewed by an admin before anyone sees them
  def create
    @job_post = current_user.job_posts.build(job_post_params)
    authorize @job_post
    rate_limit!(:job_post_suggestion)
    @job_post.status = "pending"

    if @job_post.save
      rate_limiter.track_limit_by_action(:job_post_suggestion)
      flash[:global_notice] = I18n.t("views.job_posts.form.submitted")
      redirect_to job_posts_path
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    authorize @job_post
  end

  def update
    authorize @job_post
    @job_post.assign_attributes(job_post_params)
    # An author's edit (link included) is reviewed again before it's shown
    @job_post.status = "pending" if !admin? && @job_post.changed? && !@job_post.status_pending?

    if @job_post.save
      redirect_to job_posts_path, notice: I18n.t("views.job_posts.form.updated")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # Save / unsave (toggle). Plain form post, so it works without JavaScript; JSON for scripts.
  # GET /jobs/saved.json: saved jobs still open or in progress, with their official PDFs
  def saved
    return head(:unauthorized) unless current_user

    jobs = JobPost.available.joins(:saved_jobs).where(saved_jobs: { user_id: current_user.id })
      .order("saved_jobs.created_at DESC").limit(30).includes(:updates)
    response.headers["Cache-Control"] = "private, no-store"
    render json: jobs.map { |job|
      pdfs = ([job.notification_url] + job.updates.map(&:url)).compact.select { |url| url.match?(%r{\Ahttps://.+\.pdf(\?|\z)}i) }
      { path: job.path, title: job.title, organization: job.organization_name, pdf_urls: pdfs.uniq.first(5) }
    }
  end

  def save
    authorize @job_post, :show?
    # Only posts that are (or were) public can be saved
    raise ActiveRecord::RecordNotFound unless @job_post.status.in?(%w[published expired archived])

    saved = current_user.saved_jobs.find_by(job_post: @job_post)
    begin
      saved ? saved.destroy : current_user.saved_jobs.create!(job_post: @job_post)
    rescue ActiveRecord::RecordNotUnique
      # A double tap saved it a moment ago
    end

    respond_to do |format|
      format.html { redirect_back fallback_location: job_post_path(@job_post) }
      format.json { render json: { saved: saved.nil? } }
    end
  end

  private

  # A URL an admin changed on purpose redirects (301) to the current one
  def set_job_post
    slug = params[:slug] || params[:id]
    @job_post = JobPost.find_by(slug: slug)
    return if @job_post

    moved = JobPost.find_by_previous_slug(slug)
    raise ActiveRecord::RecordNotFound unless moved && action_name == "show"

    redirect_to job_post_path(moved), status: :moved_permanently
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
    names = JobPost.available.pluck(:tags_array).flatten.tally.sort_by { |name, count| [-count, name] }.first(40).map(&:first)
    names << @filters[:tag] if @filters[:tag] && names.exclude?(@filters[:tag])
    names
  end

  def job_alerts_on?
    current_user&.notification_setting&.mobile_job_notifications || false
  end

  def admin?
    current_user&.any_admin?
  end

  def can_manage?(job_post)
    current_user.present? && (job_post.user_id == current_user.id || admin?)
  end

  def job_post_params
    # No tags here: an admin tags a suggestion when reviewing it
    params.require(:job_post).permit(:title, :description, :post_type, :state, :organization_name,
                                     :department, :location, :deadline_at, :exam_date, :employment_type,
                                     :salary_range, :qualification, :vacancies, :link, :apply_url,
                                     :notification_url, :official_website, :source_name, :source_url,
                                     qualification_levels: [])
  end
end
