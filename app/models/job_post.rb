class JobPost < ApplicationRecord
  # Replaced by `status`; dropped in the next release (after this one is deployed everywhere)
  self.ignored_columns += %w[published approved]

  # A copy of the notification PDF for when the official site is down (admin upload)
  mount_uploader :notification_mirror, PdfMirrorUploader

  include PgSearch::Model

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

  # Fixed lists, so filters and job alerts work. Older posts may still carry free-text values.
  CATEGORIES = %w[ssc banking railway upsc state_psc police defence teaching engineering medical other].freeze
  STATES = [
    "All India", "Andaman and Nicobar Islands", "Andhra Pradesh", "Arunachal Pradesh", "Assam", "Bihar",
    "Chandigarh", "Chhattisgarh", "Dadra and Nagar Haveli and Daman and Diu", "Delhi", "Goa", "Gujarat",
    "Haryana", "Himachal Pradesh", "Jammu and Kashmir", "Jharkhand", "Karnataka", "Kerala", "Ladakh",
    "Lakshadweep", "Madhya Pradesh", "Maharashtra", "Manipur", "Meghalaya", "Mizoram", "Nagaland", "Odisha",
    "Puducherry", "Punjab", "Rajasthan", "Sikkim", "Tamil Nadu", "Telangana", "Tripura", "Uttar Pradesh",
    "Uttarakhand", "West Bengal"
  ].freeze
  QUALIFICATION_LEVELS = %w[10th 12th iti diploma graduate post_graduate b_ed].freeze

  # Each category is followed through its tag, so following #ssc brings both posts and SSC jobs (feed, alerts)
  CATEGORY_TAGS = {
    "ssc" => "ssc", "banking" => "banking", "railway" => "railway", "upsc" => "upsc", "state_psc" => "psc",
    "police" => "police", "defence" => "defence", "teaching" => "teaching", "engineering" => "engineering",
    "medical" => "medical"
  }.freeze

  CLOSED_LIST_DAYS = 30
  CLOSING_SOON_DAYS = 7
  NEW_DAYS = 3
  HEX_COLOR = /\A#(\h{3}|\h{6})\z/

  validates :title, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :post_type, inclusion: { in: POST_TYPES.values }, allow_nil: true
  validates :employment_type, inclusion: { in: %w[full_time part_time contract internship temporary] }, allow_nil: true
  validates :vacancies, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :age_min, :age_max, numericality: { only_integer: true, in: 10..80 }, allow_nil: true
  validates :salary_min, :salary_max, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :category, inclusion: { in: CATEGORIES }, allow_blank: true, if: :category_changed?
  validates :state, inclusion: { in: STATES }, allow_blank: true, if: :state_changed?
  # Shown as a colour in style attributes: hex only
  validates :color, format: { with: HEX_COLOR }, allow_blank: true
  validate :link_format
  # A scheduled post without a publish time would never be published
  validates :starts_at, presence: true, if: :status_scheduled?
  validate :official_urls_format
  validate :qualification_levels_known
  validate :key_dates_format

  before_validation :generate_slug, on: :create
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
  scope :by_category, ->(category) { where(category: category) }
  scope :recent, -> { order(position: :asc, published_at: :desc, created_at: :desc) }
  scope :featured, -> { available.where(featured: true).recent.limit(8).includes(:updates) }
  scope :pending_approval, -> { status_pending }
  scope :closing_soon, lambda {
    available.where(post_type: POST_TYPES[:online_form])
      .where(deadline_at: Time.current.beginning_of_day..CLOSING_SOON_DAYS.days.from_now.end_of_day)
  }

  pg_search_scope :search_job_posts,
                  against: %i[title description organization_name category department],
                  using: { tsearch: { prefix: true } }

  # Moves posts through their lifecycle (JobPosts::LifecycleWorker).
  def self.advance_lifecycle!(now: Time.current)
    status_scheduled.where(starts_at: ..now).find_each { |post| post.move_to_status!("published") }
    status_published.where(expires_at: ..now).find_each { |post| post.move_to_status!("expired") }
    status_expired.where(expires_at: ..(now - CLOSED_LIST_DAYS.days)).find_each { |post| post.move_to_status!("archived") }
  end

  # A status change from the lifecycle: never left undone because old data fails a newer validation (logged)
  def move_to_status!(new_status)
    self.status = new_status
    return if save

    Rails.logger.warn("JobPost #{id}: #{new_status} saved without validation (#{errors.full_messages.to_sentence})")
    save(validate: false)
  end

  # The tag this post's category is followed through (nil if the category has no tag on this site)
  def tag
    name = CATEGORY_TAGS[category]
    return unless name

    @tag ||= Tag.find_by(name: name)
  end

  # The stage added last (the timeline itself is in date order), if the recruitment has moved past its notice
  def current_update
    updates.max_by(&:created_at)
  end

  # A new stage: becomes the post's listing type, keeps the post current until the stage is over, and brings
  # a closed or archived post back (the recruitment moved on). Called by JobPostUpdate.
  def stage_added!(update)
    self.post_type = JobPostUpdate::LISTING_TYPE.fetch(update.kind, post_type)
    self.exam_date = update.event_date if %w[admit_card exam].include?(update.kind) && update.event_date
    until_date = update.current_until
    self.expires_at = [expires_at, until_date&.beginning_of_day].compact.max if until_date
    self.status = "published" if (status_expired? || status_archived?) && (until_date.nil? || until_date.future?)
    save!
  end

  def to_param
    slug
  end

  def path
    "/jobs/#{slug}"
  end

  def available?
    status_published?
  end

  # Applications closed (or the post is out of date)
  def closed?
    status_expired? || status_archived? || (online_form? && deadline_at.present? && deadline_at.end_of_day.past?)
  end

  def online_form?
    post_type == POST_TYPES[:online_form]
  end

  def days_left
    return unless deadline_at

    (deadline_at.to_date - Time.zone.today).to_i
  end

  # :closed, :closing_soon, :open (online forms); :exam (admit cards with an upcoming exam); :out (results);
  # :stage (a later stage such as interview or medical, see #current_update)
  def display_status
    return :closed if status_expired? || status_archived?

    update = current_update
    if update && update.kind != "online_form"
      return :exam if %w[admit_card exam].include?(update.kind) && update.event_date && update.event_date >= Time.zone.today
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

  def related_jobs(limit: 4)
    JobPost.available
      .where.not(id: id)
      .where(category.present? ? { category: category } : { post_type: post_type })
      .recent
      .limit(limit)
      .includes(:updates)
  end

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

  def normalize_lists
    self.qualification_levels = Array(qualification_levels).compact_blank.uniq
    return unless key_dates.is_a?(Array)

    self.key_dates = key_dates.filter_map do |entry|
      next unless entry.respond_to?(:to_h)

      entry = entry.to_h.stringify_keys.slice("label", "date")
      entry if entry["label"].present? && entry["date"].present?
    end
  end

  def generate_slug
    return if slug.present? || title.blank?

    base_slug = title.parameterize
    self.slug = base_slug
    counter = 1
    while JobPost.exists?(slug: slug)
      self.slug = "#{base_slug}-#{counter}"
      counter += 1
    end
  end

  # Followers of the category's tag hear about a new post once, when it's first published (not when a new
  # stage reopens it: the people who saved it are told about stages)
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
    return if will_save_change_to_expires_at? && expires_at.present? # set on purpose (a new stage)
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

  # The old flags, kept for one release so anything still reading them sees the same thing
  # "Last date extended" (common for government jobs): a closed post whose end moved into the future is open again
  def reopen_if_extended
    return unless status_expired? || status_archived?
    return unless (deadline_at_changed? || expires_at_changed?) && expires_at&.future?

    self.status = "published"
  end
end
