module Admin
  class JobPostsController < Admin::ApplicationController
    include TagListParam

    layout "admin"

    PER_PAGE = 50
    BULK_ACTIONS = %w[publish expire archive feature unfeature delete].freeze

    before_action :find_job_post, only: %i[show edit update destroy approve duplicate]

    JOB_POST_ALLOWED_PARAMS = [
      :title, :description, :post_type, :link, :color, :tag_list, :state, :organization_name, :department,
      :location, :deadline_at, :exam_date, :starts_at, :expires_at, :employment_type, :salary_range,
      :salary_min, :salary_max, :age_min, :age_max, :application_fee, :qualification, :vacancies, :apply_url,
      :notification_url, :notification_mirror, :remove_notification_mirror, :official_website, :source_name,
      :source_url, :status, :position, :featured, :slug,
      { qualification_levels: [], key_dates: %i[label date] }
    ].freeze

    # Tabs by status, search, filters by type / tag / "last date within 7 days"
    def index
      @status_counts = JobPost.group(:status).count
      @job_posts = JobPost.includes(:user).order(created_at: :desc)
      @job_posts = @job_posts.where(status: params[:status]) if JobPost::STATUSES.include?(params[:status])
      @job_posts = @job_posts.where(post_type: params[:post_type]) if JobPost::POST_TYPES.value?(params[:post_type])
      @job_posts = @job_posts.tagged_with_any(params[:tag].to_s.delete_prefix("#").downcase) if params[:tag].present?
      if params[:expiring].present?
        @job_posts = @job_posts.where(deadline_at: Time.current.beginning_of_day..JobPost::CLOSING_SOON_DAYS.days.from_now)
      end
      if params[:search].present?
        @job_posts = @job_posts.where("job_posts.title ILIKE :search OR job_posts.organization_name ILIKE :search",
                                      search: "%#{JobPost.sanitize_sql_like(params[:search])}%")
      end
      @job_posts = @job_posts.page(params[:page]).per(PER_PAGE)
    end

    def show
      redirect_to edit_admin_job_post_path(@job_post)
    end

    def new
      @job_post = JobPost.new(status: "draft", key_dates: [{ "label" => "Last date to apply", "date" => "" }])
    end

    def create
      @job_post = JobPost.new(job_post_attributes.merge(user: current_user))
      @job_post.status = submitted_status || @job_post.status || "draft"

      if @job_post.save
        redirect_to edit_admin_job_post_path(@job_post), notice: "Job post saved (#{@job_post.status})."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit; end

    def update
      @job_post.assign_attributes(job_post_attributes)
      @job_post.status = submitted_status if submitted_status

      if @job_post.save
        redirect_to edit_admin_job_post_path(@job_post), notice: I18n.t("admin.job_posts_controller.updated")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    # Pending suggestion → published
    def approve
      @job_post.update(status: "published")
      redirect_back fallback_location: admin_job_posts_path, notice: "Job post published."
    end

    # A new draft with the same details (next year's notice, another state's version)
    def duplicate
      copy = @job_post.dup
      copy.assign_attributes(slug: nil, status: "draft", title: "#{@job_post.title} (copy)", published_at: nil,
                             featured: false, user: current_user, source_fingerprint: nil, previous_slugs: [],
                             tag_list: @job_post.tag_names)
      if copy.save
        redirect_to edit_admin_job_post_path(copy), notice: "Copied as a draft."
      else
        redirect_back fallback_location: admin_job_posts_path, alert: copy.errors_as_sentence
      end
    end

    def bulk
      ids = Array(params[:ids]).map(&:to_i)
      action = params[:bulk_action].to_s
      if ids.empty? || BULK_ACTIONS.exclude?(action)
        redirect_back fallback_location: admin_job_posts_path, alert: "Select posts and an action."
        return
      end

      posts = JobPost.where(id: ids)
      count = posts.count
      case action
      when "publish" then posts.find_each { |post| post.update(status: "published") }
      when "expire" then posts.find_each { |post| post.update(status: "expired") }
      when "archive" then posts.find_each { |post| post.update(status: "archived") }
      when "feature" then posts.update_all(featured: true, updated_at: Time.current)
      when "unfeature" then posts.update_all(featured: false, updated_at: Time.current)
      when "delete" then posts.destroy_all
      end
      redirect_back fallback_location: admin_job_posts_path, notice: "#{action.humanize}: #{count} posts."
    end

    def destroy
      if @job_post.destroy
        redirect_to admin_job_posts_path, notice: "Job post deleted."
      else
        redirect_to admin_job_posts_path, alert: "Failed to delete job post."
      end
    end

    # CSV import: upload and check (nothing saved); the checked file waits in the cache for "Import"
    def import
      return unless request.post?

      csv_text = params[:file]&.read.to_s
      @import = JobPosts::CsvImport.new(csv_text, user: current_user)
      return if @import.error || @import.ok_rows.empty?

      @import_token = SecureRandom.hex(12)
      Rails.cache.write(import_cache_key(@import_token), csv_text, expires_in: 30.minutes)
    end

    def commit_import
      csv_text = Rails.cache.read(import_cache_key(params[:token].to_s))
      unless csv_text
        redirect_to import_admin_job_posts_path, alert: "The checked file has expired. Upload it again."
        return
      end

      import = JobPosts::CsvImport.new(csv_text, user: current_user)
      created, updated = import.save!
      Rails.cache.delete(import_cache_key(params[:token].to_s))
      Audit::Logger.log(:internal, current_user, { action: "job_posts_csv_import", created: created, updated: updated })
      redirect_to admin_job_posts_path(status: "pending"),
                  notice: "Imported: #{created} new (pending review), #{updated} updated."
    end

    def import_template
      send_data JobPosts::CsvImport.template_csv, filename: "job-posts.csv", type: "text/csv"
    end

    private

    # The checked file belongs to the admin who checked it
    def import_cache_key(token)
      "admin_job_posts_import:#{current_user.id}:#{token}"
    end

    def find_job_post
      @job_post = JobPost.find_by_param!(params[:id])
    end

    # "Save draft" / "Schedule" / "Publish" buttons
    def submitted_status
      value = params[:commit_status].to_s
      value if %w[draft scheduled published].include?(value)
    end

    def job_post_attributes
      attributes = params.require(:job_post).permit(JOB_POST_ALLOWED_PARAMS).to_h
      attributes["key_dates"] = Array(attributes["key_dates"]).map(&:to_h) if attributes.key?("key_dates")
      attributes["tag_list"] = parse_tag_list(attributes["tag_list"]) if attributes.key?("tag_list")
      attributes
    end
  end
end
