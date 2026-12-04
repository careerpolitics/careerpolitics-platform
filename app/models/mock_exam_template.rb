class MockExamTemplate < ApplicationRecord
  include PgSearch::Model
  include Taggable
  # Final URL on first publish, kept since; old URLs redirect (#published_for_slug?). Leave the year out of the
  # title: one test page builds up over the years.
  include PublishableSlug
  include PurgesTagHub

  # The exam is in the tags (the same ones posts and jobs use: following #ssc brings all three); the old category
  # column is dropped in a later migration
  self.ignored_columns += %w[exam_category]

  MAX_TAG_LIST_SIZE = 4

  # Up to MAX_TAG_LIST_SIZE existing tags; the first is the primary one, kept in tag_id (tag) for the code that
  # needs a single tag (the card's initials, the follow button, structured data)
  acts_as_taggable_on :tags

  belongs_to :subforem, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :tag, optional: true

  # Attempts first: their responses point at the bank questions
  has_many :mock_exam_attempts, dependent: :destroy
  has_many :mock_exam_questions, dependent: :destroy
  has_many :saved_mock_exams, dependent: :delete_all
  has_one :mock_exam_template_stat, dependent: :destroy

  enum :question_display_mode, { one_at_a_time: 0, all_at_once: 1 }
  enum :difficulty_level, { easy: 0, medium: 1, hard: 2, mixed: 3 }

  validates :title, presence: true, length: { maximum: 200 }
  validates :slug, presence: true, uniqueness: true
  validates :total_questions, presence: true, numericality: { greater_than: 0, only_integer: true }
  validates :duration_minutes, presence: true, numericality: { greater_than: 0, only_integer: true }
  validates :marks_per_correct, presence: true, numericality: { greater_than: 0 }
  validates :negative_marks_per_wrong, presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :sections_config, presence: true
  validates :tag, presence: true, on: :create
  validate :tags_known, if: :tag_list_changed?

  # A test given only a tag (older code, the AI generator) gets it as its tag list
  before_validation :tags_from_primary_tag, if: -> { tag && tag_list.empty? }
  before_validation :primary_tag_from_tags, if: :tag_list_changed?
  before_validation :total_from_section_times
  validate :section_times_all_or_none
  after_commit :announce_new_test, on: %i[create update], if: :newly_published?

  scope :active_published, -> { where(active: true, published: true) }
  # Tagged with any of [tag_names]
  scope :tagged_with_any, lambda { |tag_names|
    where("mock_exam_templates.tags_array && ARRAY[?]::text[]", Array(tag_names).map(&:to_s))
  }
  pg_search_scope :search_mock_exams,
                  against: %i[title description cached_tag_list],
                  using: { tsearch: { prefix: true } }
  scope :for_subforem, ->(subforem) { where(subforem_id: [subforem&.id, nil]) }

  # Of [template_ids], the tests whose published questions can be read in Hindi too (the language badge)
  def self.hindi_ids(template_ids)
    MockExamQuestion.where(mock_exam_template_id: template_ids, mock_exam_attempt_id: nil, set_published: true)
      .where.not(text_hi: [nil, ""]).distinct.pluck(:mock_exam_template_id).to_set
  end

  # { template id => number of published sets } for [template_ids]
  def self.published_set_counts(template_ids)
    MockExamQuestion.where(mock_exam_template_id: template_ids, mock_exam_attempt_id: nil, set_published: true)
      .where.not(pool_set: nil).group(:mock_exam_template_id).distinct.count(:pool_set)
  end

  # Public (PublishableSlug assigns the final URL the first time this is true)
  def published_for_slug?
    published? && active?
  end

  # The test's tag names, primary first
  def tag_names
    tags_array.presence || Array(tag&.name)
  end

  def max_possible_score
    total_questions * marks_per_correct
  end

  def pool_questions
    mock_exam_questions.where(mock_exam_attempt_id: nil)
  end

  def pool_size
    pool_questions.count
  end

  def pool_ready?
    published_pool_size >= total_questions
  end

  def published_pool_size
    pool_questions.where(set_published: true).count
  end

  def available_sets
    pool_questions.where.not(pool_set: nil)
                  .group(:pool_set)
                  .order(:pool_set)
                  .count
  end

  def published_sets
    pool_questions.where.not(pool_set: nil)
                  .where(set_published: true)
                  .group(:pool_set)
                  .order(:pool_set)
                  .count
  end

  def set_questions(set_number)
    pool_questions.where(pool_set: set_number).order(:position)
  end

  def set_published?(set_number)
    pool_questions.where(pool_set: set_number, set_published: true).exists?
  end

  # Labels of several sets from one query
  def set_labels(set_numbers)
    dates = pool_questions.where(pool_set: set_numbers.compact.uniq).group(:pool_set).minimum(:created_at)
    set_numbers.compact.uniq.index_with { |set_number| set_label(set_number, set_date: dates[set_number]) }
  end

  def set_label(set_number, set_date: :lookup)
    set_date = set_questions(set_number).minimum(:created_at) if set_date == :lookup
    if set_date
      "#{set_date.strftime("%d-%m")}-#{Digest::MD5.hexdigest("#{id}-#{set_number}")[0, 3]}"
    else
      "Set #{set_number}"
    end
  end

  def published_set_count
    published_sets.size
  end

  # Timed sections (IBPS style): every section has its own duration_minutes in sections_config; each section is
  # then timed and locked in turn. Otherwise one timer for the whole test.
  def sectional_timing?
    sections = Array(sections_config)
    sections.any? && sections.all? { |section| section["duration_minutes"].to_i.positive? }
  end

  def section_durations
    Array(sections_config).map { |section| section["duration_minutes"].to_i.minutes }
  end

  def total_duration
    sectional_timing? ? section_durations.sum : duration_minutes.minutes
  end

  # Open recruitments for this exam: open job posts sharing any of the test's tags, closing soonest first
  def related_job_posts(limit: 3)
    return JobPost.none if tag_names.empty?

    JobPost.available.tagged_with_any(tag_names)
      .reorder(Arel.sql("job_posts.deadline_at ASC NULLS LAST"), published_at: :desc)
      .limit(limit)
      .includes(:updates)
  end

  # The index in sections_config of the section a question belongs to (by its name or one of its topics)
  def section_index_for(section_name)
    Array(sections_config).index do |section|
      section["name"] == section_name || Array(section["topics"]).include?(section_name)
    end
  end

  private

  # Timed sections: the test lasts as long as its sections together
  def total_from_section_times
    self.duration_minutes = section_durations.sum.in_minutes.round if sectional_timing?
  end

  def section_times_all_or_none
    timed = Array(sections_config).count { |section| section["duration_minutes"].to_i.positive? }
    return if timed.zero? || timed == Array(sections_config).size

    errors.add(:sections_config, "needs a time for every section, or for none (one timer for the whole test)")
  end

  # Existing tags only, at most MAX_TAG_LIST_SIZE
  def tags_known
    names = tag_list.to_a
    if names.size > MAX_TAG_LIST_SIZE
      errors.add(:tag_list, I18n.t("models.job_post.too_many_tags", count: MAX_TAG_LIST_SIZE))
    end
    unknown = names - Tag.where(name: names).pluck(:name)
    errors.add(:tag_list, I18n.t("models.job_post.unknown_tags", tags: unknown.join(", "))) if unknown.any?
  end

  def tags_from_primary_tag
    self.tag_list = [tag.name]
  end

  def primary_tag_from_tags
    self.tag = tag_list.first.present? ? Tag.find_by(name: tag_list.first) : nil
  end

  # Public for the first time, or again after being hidden
  def newly_published?
    return false unless published_for_slug?

    previously_new_record? || saved_change_to_published? || saved_change_to_active?
  end

  # Sets published while the test was hidden reached no one (MockExams::NotifyNewSetWorker only runs for a public
  # test): one "New mock test" push now, if it already has published sets
  def announce_new_test
    return if published_sets.empty?

    MockExams::NotifyNewSetWorker.perform_async(id, nil)
  end
end
