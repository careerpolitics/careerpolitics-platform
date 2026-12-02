class MockExamTemplate < ApplicationRecord
  include PgSearch::Model

  # The exam is the tag (the same one posts and jobs use: following #ssc brings all three); the old category
  # column is dropped in a later migration
  self.ignored_columns += %w[exam_category]

  belongs_to :subforem, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :tag, optional: true

  # Attempts first: their responses point at the bank questions
  has_many :mock_exam_attempts, dependent: :destroy
  has_many :mock_exam_questions, dependent: :destroy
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

  before_validation :generate_slug, on: :create
  before_validation :total_from_section_times
  validate :section_times_all_or_none

  scope :active_published, -> { where(active: true, published: true) }
  pg_search_scope :search_mock_exams,
                  against: %i[title description],
                  using: { tsearch: { prefix: true } }
  scope :for_subforem, ->(subforem) { where(subforem_id: [subforem&.id, nil]) }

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

  # Open recruitments for this exam: job posts whose category maps to the tag (JobPost::CATEGORY_TAGS)
  def related_job_posts(limit: 3)
    category = tag && JobPost::CATEGORY_TAGS.key(tag.name)
    return JobPost.none unless category

    JobPost.available.where(category: category)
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

  def generate_slug
    return if title.blank? || slug.present?

    self.slug = "#{title.parameterize}-#{SecureRandom.hex(4)}"
  end
end
