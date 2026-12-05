class JobPost < ApplicationRecord
  # published / approved: replaced by `status`. category: replaced by the tags. Dropped by migration 20261205130000;
  # the ignore stays until the release after it, then can go.
  self.ignored_columns += %w[published approved category]

  # A copy of the notification PDF for when the official site is down (admin upload)
  mount_uploader :notification_mirror, PdfMirrorUploader

  include PgSearch::Model
  include Taggable
  # Final URL on first publish, kept since; old URLs redirect (#published_for_slug?)
  include PublishableSlug
  include PurgesTagHub

  # Up to MAX_TAG_LIST_SIZE existing tags, like posts; the first is the primary tag (the one followed from the job
  # page). Followers of any of them hear about the job (opt-in push), and they link jobs, posts and mock tests.
  acts_as_taggable_on :tags

  # Optional: kept when the account is deleted
  belongs_to :user, optional: true
  has_many :saved_jobs, dependent: :delete_all
  # The recruitment's stages after the first notice, oldest first (JobPostUpdate)
  has_many :updates, -> { timeline }, class_name: "JobPostUpdate", dependent: :delete_all, inverse_of: :job_post

  # Lifecycle: suggested posts are pending until an admin publishes them (or schedules them); published
  # posts expire the day after their last date and stay reachable as "Closed" for CLOSED_LIST_DAYS, then
  # they're archived (page still reachable, never listed). JobPosts::LifecycleWorker moves them along.
  STATUSES = %w[draft pending scheduled published expired archived].freeze
  enum :status, STATUSES.index_with(&:itself), prefix: true, validate: true

  POST_TYPES = {
    online_form: "online_form",
    admit_card: "admit_card",
    new_update: "new_update", # shown as "Result"
    answer_key: "answer_key"
  }.freeze

  STATES = [
    "All India", "Andaman and Nicobar Islands", "Andhra Pradesh", "Arunachal Pradesh", "Assam", "Bihar",
    "Chandigarh", "Chhattisgarh", "Dadra and Nagar Haveli and Daman and Diu", "Delhi", "Goa", "Gujarat",
    "Haryana", "Himachal Pradesh", "Jammu and Kashmir", "Jharkhand", "Karnataka", "Kerala", "Ladakh",
    "Lakshadweep", "Madhya Pradesh", "Maharashtra", "Manipur", "Meghalaya", "Mizoram", "Nagaland", "Odisha",
    "Puducherry", "Punjab", "Rajasthan", "Sikkim", "Tamil Nadu", "Telangana", "Tripura", "Uttar Pradesh",
    "Uttarakhand", "West Bengal"
  ].freeze
  QUALIFICATION_LEVELS = %w[10th 12th iti diploma graduate post_graduate b_ed].freeze

  MAX_TAG_LIST_SIZE = 4
  CLOSED_LIST_DAYS = 30
  CLOSING_SOON_DAYS = 7
  NEW_DAYS = 3
  # A stage changed this recently shows as "Updated … ago" on cards
  RECENTLY_UPDATED_DAYS = 7
  HEX_COLOR = /\A#(\h{3}|\h{6})\z/

  validates :title, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :post_type, inclusion: { in: POST_TYPES.values }, allow_nil: true
  validates :employment_type, inclusion: { in: %w[full_time part_time contract internship temporary] }, allow_nil: true
  validates :vacancies, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :age_min, :age_max, numericality: { only_integer: true, in: 10..80 }, allow_nil: true
  validates :salary_min, :salary_max, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :state, inclusion: { in: STATES }, allow_blank: true, if: :state_changed?
  # Shown as a colour in style attributes: hex only
  validates :color, format: { with: HEX_COLOR }, allow_blank: true
  validate :link_format
  # A scheduled post without a publish time would never be published
  validates :starts_at, presence: true, if: :status_scheduled?
  validate :official_urls_format
  validate :qualification_levels_known
  validate :key_dates_format
  validate :tags_known, if: :tag_list_changed?

  before_validation :normalize_lists
  before_save :set_published_at
  before_save :default_expires_at
  before_save :reopen_if_extended
  after_commit :notify_followers, if: :newly_published?

  # Listed publicly: open posts, and closed ones for CLOSED_LIST_DAYS ("Show closed")
  scope :listed, -> { where(status: %w[published expired]) }
  # Open (accepting applications / current); what search and the sitemap show
  scope :available, -> { status_published }
  scope :by_post_type, ->(type) { where(post_type: type) }
  # Tagged with any of [tag_names]
  scope :tagged_with_any, ->(tag_names) { where("job_posts.tags_array && ARRAY[?]::text[]", Array(tag_names).map(&:to_s)) }
  scope :recent, -> { order(position: :asc, published_at: :desc, created_at: :desc) }
  scope :featured, -> { available.where(featured: true).recent.limit(8).includes(:updates) }
  scope :pending_approval, -> { status_pending }
  scope :closing_soon, lambda {
    available.where(post_type: POST_TYPES[:online_form])
      .where(deadline_at: Time.current.beginning_of_day..CLOSING_SOON_DAYS.days.from_now.end_of_day)
  }

  pg_search_scope :search_job_posts,
                  against: %i[title description organization_name department cached_tag_list],
                  using: { tsearch: { prefix: true } }

  # Moves posts through their lifecycle (JobPosts::LifecycleWorker).
  def self.advance_lifecycle!(now: Time.current)
    status_scheduled.where(starts_at: ..now).find_each { |post| post.move_to_status!("published") }
    status_published.where(expires_at: ..now).find_each { |post| post.move_to_status!("expired") }
    status_expired.where(expires_at: ..(now - CLOSED_LIST_DAYS.days)).find_each { |post| post.move_to_status!("archived") }
  end

  # The post an admin URL points at: by slug (what #to_param gives), or by id for old all-digit links. A slug that
  # starts with digits ("72nd-bpsc-cce-2026") is never read as an id.
  # Admin URLs: the slug, one the post had before (its temporary one from before the first publish, or one an admin
  # changed), or an old all-digit id link
  def self.find_by_param!(param)
    param = param.to_s
    find_by(slug: param) || find_by_previous_slug(param) ||
      (param.match?(/\A\d+\z/) ? find(param) : raise(ActiveRecord::RecordNotFound))
  end

  # A status change from the lifecycle: never left undone because old data fails a newer validation (logged)
  def move_to_status!(new_status)
    self.status = new_status
    return if save

    Rails.logger.warn("JobPost #{id}: #{new_status} saved without validation (#{errors.full_messages.to_sentence})")
    save(validate: false)
  end

  # The post's tag names, primary first
  def tag_names
    tags_array
  end

  def primary_tag_name
    tags_array.first
  end

  # The primary tag (nil if the post has no tags)
  def primary_tag
    return unless primary_tag_name

    @primary_tag ||= Tag.find_by(name: primary_tag_name)
  end

  # The current stage: the one added, or whose date was set or changed, last (the timeline itself is in date order).
  # nil while the recruitment hasn't moved past its notice.
  def current_update
    updates.max_by { |update| [update.current_since || update.created_at, update.id] }
  end

  # The post's listing type, exam date, last date and end, worked out again from its stages. Called by
  # JobPostUpdate after a stage is added, edited or deleted:
  # - the current stage gives the listing type (a reopened form makes it an online form again);
  # - the latest dated online form stage gives the last date ("Applications reopened" sets the new one);
  # - the latest dated admit card / exam stage gives the exam date (its first day, for exams over several days);
  # - the post stays current while any stage does, and indefinitely while an exam, admit card or interview
  #   stage has no date yet ("date to be announced"); a closed post whose stages are current again is reopened.
  def recalculate_from_stages!
    stages = updates.reload.to_a
    current = current_update
    self.post_type = JobPostUpdate::LISTING_TYPE.fetch(current.kind, post_type) if current

    form = stages.select { |stage| stage.kind == "online_form" && stage.event_date }.max_by(&:event_date)
    self.deadline_at = form.event_date.beginning_of_day if form
    exam = stages.select { |stage| %w[admit_card exam].include?(stage.kind) && stage.event_date }.max_by(&:event_date)
    self.exam_date = exam.first_day if exam

    if stages.any?
      self.expires_at = stages_end(stages)
      @expires_at_from_stages = true # may be nil on purpose (open-ended): no default end
    end
    self.status = "published" if (status_expired? || status_archived?) && (expires_at.nil? || expires_at.future?)
    save!
  ensure
    @expires_at_from_stages = false
  end

  # The saved slug: a form shown again after a failed save (a first publish assigns the final slug before validating;
  # an admin can edit the slug) must still post to the URL the record has, not the one it didn't get
  def to_param
    (persisted? && slug_in_database.presence) || slug
  end

  def path
    "/jobs/#{slug}"
  end

  def available?
    status_published?
  end

  def published_for_slug?
    status_published?
  end

  # Applications closed (or the post is out of date). A recruitment whose current stage is a later one (an exam,
  # even one whose date is to be announced) isn't closed: it has moved on from its application form.
  def closed?
    return true if status_expired? || status_archived?
    return false if current_update && current_update.kind != "online_form"

    online_form? && deadline_at.present? && deadline_at.end_of_day.past?
  end

  def online_form?
    post_type == POST_TYPES[:online_form]
  end

  def days_left
    return unless deadline_at

    (deadline_at.to_date - Time.zone.today).to_i
  end

  # :closed, :closing_soon, :open (online forms); :exam (an exam or admit card with an upcoming exam);
  # :awaiting (the exam was held, the result isn't out); :tba (the current stage's date is to be announced);
  # :out (results); :stage (a later stage such as interview or medical, see #current_update)
  def display_status
    return :closed if status_expired? || status_archived?

    update = current_update
    if update && update.kind != "online_form"
      return :tba if update.open_ended?
      if %w[admit_card exam].include?(update.kind) && update.event_date
        return update.event_date >= Time.zone.today ? :exam : :awaiting
      end
      return :out if %w[result final_result answer_key].include?(update.kind)

      return :stage
    end
    return :closed if closed?

    if online_form?
      days_left && days_left <= CLOSING_SOON_DAYS ? :closing_soon : :open
    elsif post_type == POST_TYPES[:admit_card]
      exam_date.present? && exam_date >= Time.zone.today ? :exam : :out
    else
      :out
    end
  end

  def badge_type
    return "last_day" if online_form? && !closed? && days_left&.zero?
    return "new" if new?

    nil
  end

  def new?
    published_at.present? && published_at > NEW_DAYS.days.ago
  end

  # When the current stage was added or its date changed, if that was within RECENTLY_UPDATED_DAYS (cards show
  # "Updated 2 days ago: admit card"); nil otherwise
  def recently_updated_at
    since = current_update&.then { |update| update.current_since || update.created_at }
    since if since && since > RECENTLY_UPDATED_DAYS.days.ago
  end

  # [{ label:, date: Date }], oldest first: the structured list, else what the older fields say
  def important_dates_list
    dates = Array(key_dates).filter_map do |entry|
      next if entry["label"].blank?

      { label: entry["label"].to_s, date: Date.parse(entry["date"].to_s) }
    rescue Date::Error
      nil
    end
    if dates.empty?
      dates << { label: I18n.t("views.job_posts.show.last_date"), date: deadline_at.to_date } if deadline_at
      dates << { label: I18n.t("views.job_posts.show.exam_date"), date: exam_date } if exam_date
    end
    dates.sort_by { |entry| entry[:date] }
  end

  def next_important_date
    important_dates_list.find { |entry| entry[:date] >= Time.zone.today }
  end

  # The official page to apply on (or download the admit card / check the result)
  def apply_link
    apply_url.presence || (link if external_link?)
  end

  # Path of the companion article on this site, if the post links to one
  def article_path
    raw = link.to_s.strip
    return if raw.blank?
    return (raw.start_with?("/jobs") ? nil : raw) if raw.start_with?("/")

    uri = URI.parse(raw)
    uri.request_uri if uri.host.present? && uri.host == URL.domain && !uri.path.to_s.start_with?("/jobs")
  rescue URI::InvalidURIError
    nil
  end

  # Open jobs sharing any of this post's tags, the most shared tags first (or of the same type, without tags)
  def related_jobs(limit: 4)
    scope = JobPost.available.where.not(id: id)
    scope = if tag_names.any?
              scope.tagged_with_any(tag_names).reorder(Arel.sql(JobPost.sanitize_sql_array([
                "cardinality(ARRAY(SELECT unnest(job_posts.tags_array) INTERSECT SELECT unnest(ARRAY[?]::text[]))) DESC",
                tag_names,
              ])))
            else
              scope.where(post_type: post_type)
            end
    scope.order(position: :asc, published_at: :desc, created_at: :desc).limit(limit).includes(:updates)
  end

  # Published mock tests sharing any of this post's tags ("Practise for this exam")
  def employment_type_schema_value
    return nil if employment_type.blank?

    {
      "full_time" => "FULL_TIME",
      "part_time" => "PART_TIME",
      "contract" => "CONTRACTOR",
      "internship" => "INTERN",
      "temporary" => "TEMPORARY"
    }[employment_type]
  end

  private

  # Until when the stages keep the post current: open-ended (nil) while an exam-like stage has no date yet;
  # otherwise the latest end of any stage, never before the day after the post's own last date
  def stages_end(stages)
    return if stages.any?(&:open_ended?)

    ends = stages.filter_map(&:current_until)
    ends << deadline_at.to_date.tomorrow if online_form? && deadline_at
    ends.max&.beginning_of_day
  end

  def external_link?
    link.to_s.match?(%r{\Ahttps?://}) && article_path.nil?
  end

  def link_format
    return if link.blank?
    # A path on this site (/..., but not //host or /\host, which browsers treat as another site) or an http(s) URL
    return if link.match?(%r{\A/(?![/\\])}) || link.match?(%r{\Ahttps?://})

    errors.add(:link, "must be a valid URL (starting with http://, https://, or /)")
  end

  # Used as hrefs: http(s) only, never javascript: and the like
  def official_urls_format
    %i[apply_url notification_url official_website source_url].each do |attribute|
      value = public_send(attribute)
      next if value.blank? || value.match?(%r{\Ahttps?://\S+\z})

      errors.add(attribute, "must start with http:// or https://")
    end
  end

  def qualification_levels_known
    unknown = Array(qualification_levels) - QUALIFICATION_LEVELS
    errors.add(:qualification_levels, "has unknown values: #{unknown.join(', ')}") if unknown.any?
  end

  def key_dates_format
    return if key_dates.is_a?(Array) && key_dates.all? { |entry| entry.is_a?(Hash) }

    errors.add(:key_dates, "must be a list of dates")
  end

  # Existing tags only (a typo such as #bpsc_exam would silently reach nobody), at most MAX_TAG_LIST_SIZE
  def tags_known
    names = tag_list.to_a
    if names.size > MAX_TAG_LIST_SIZE
      errors.add(:tag_list, I18n.t("models.job_post.too_many_tags", count: MAX_TAG_LIST_SIZE))
    end
    unknown = names - Tag.where(name: names).pluck(:name)
    errors.add(:tag_list, I18n.t("models.job_post.unknown_tags", tags: unknown.join(", "))) if unknown.any?
  end

  def normalize_lists
    self.qualification_levels = Array(qualification_levels).compact_blank.uniq
    return unless key_dates.is_a?(Array)

    self.key_dates = key_dates.filter_map do |entry|
      next unless entry.respond_to?(:to_h)

      entry = entry.to_h.stringify_keys.slice("label", "date")
      entry if entry["label"].present? && entry["date"].present?
    end
  end

  # Followers of the post's tags hear about a new post once, when it's first published (not when a new stage
  # reopens it: stages reach them only when the team announces one, JobPostUpdate#announce)
  def newly_published?
    return false unless saved_change_to_status? && status_published?

    %w[draft pending scheduled].include?(saved_change_to_status.first.to_s) || saved_change_to_status.first.nil?
  end

  def notify_followers
    JobPosts::NotifyFollowersWorker.perform_async(id)
  end

  def set_published_at
    self.published_at = Time.current if status_published? && published_at.nil?
  end

  # Online forms close the day after the last date; admit cards after the exam; others when archived
  def default_expires_at
    return if @expires_at_from_stages
    return if will_save_change_to_expires_at? && expires_at.present? # set on purpose
    return if expires_at.present? && !deadline_at_changed? && !exam_date_changed?

    candidate = if online_form? && deadline_at
                  deadline_at.to_date.tomorrow.beginning_of_day
                elsif post_type == POST_TYPES[:admit_card] && exam_date
                  exam_date.tomorrow.beginning_of_day
                end
    return unless candidate

    # A changed last date sets the end; a new exam date only ever moves it later (a stage may have extended it)
    self.expires_at = deadline_at_changed? || expires_at.nil? ? candidate : [expires_at, candidate].max
  end

  # "Last date extended" (common for government jobs): a closed post whose end moved into the future is open again
  def reopen_if_extended
    return unless status_expired? || status_archived?
    return unless (deadline_at_changed? || expires_at_changed?) && expires_at&.future?

    self.status = "published"
  end
end
