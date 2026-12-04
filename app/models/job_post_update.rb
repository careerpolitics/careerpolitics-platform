# One stage of a recruitment after its first notice (admit card, exam, answer key, result, interview,
# document verification, medical, final result…). The job page shows them as a timeline. Stages are added as
# they're announced and can be edited (a postponed exam is a new date and a note) or deleted (mistakes); each
# change works the post out again from its stages (JobPost#recalculate_from_stages!). Saving a job is a bookmark,
# so a stage notifies no one unless the team ticks "Announce to tag followers" (#announce).
class JobPostUpdate < ApplicationRecord
  KINDS = %w[
    notification online_form admit_card exam answer_key result interview document_verification medical
    final_result other
  ].freeze

  # Stages that happen on a date; the others are announcements
  EVENT_KINDS = %w[online_form admit_card exam interview document_verification medical].freeze
  # Stages that keep the post open while their date is to be announced (a postponed exam)
  OPEN_WHILE_UNDATED_KINDS = %w[admit_card exam interview document_verification medical].freeze
  # How long a stage keeps the post current after its date (an online form: until the day after its last date)
  ANNOUNCEMENT_DAYS = 30
  # "Announce to tag followers" starts ticked for these (admit cards, exams and their date changes, reopened forms,
  # results, and "Update" stages such as a cancellation notice)
  ANNOUNCED_BY_DEFAULT = %w[online_form admit_card exam result final_result other].freeze

  # The listing tab a stage belongs to (JobPost#post_type), if it changes it
  LISTING_TYPE = {
    "online_form" => "online_form",
    "admit_card" => "admit_card",
    "answer_key" => "answer_key",
    "result" => "new_update",
    "final_result" => "new_update"
  }.freeze

  belongs_to :job_post, touch: true
  # A copy of the stage's PDF for when the official site is down (admin upload)
  mount_uploader :pdf_mirror, PdfMirrorUploader

  # Admin form: send one push to the followers of the post's tags who turned job alerts on
  attribute :announce, :boolean, default: false

  validates :kind, inclusion: { in: KINDS }
  validates :url, format: { with: %r{\Ahttps?://\S+\z} }, allow_blank: true
  validates :title, length: { maximum: 200 }

  # Undated stages ("date to be announced") last
  scope :timeline, -> { order(Arel.sql("event_date IS NULL, event_date"), :position, :id) }

  # A new stage, or a new date, makes the stage the post's current one; a text-only edit doesn't
  before_save :mark_current, if: -> { new_record? || will_save_change_to_event_date? }
  before_create :keep_first_application_window
  after_commit :recalculate_job_post, on: %i[create update destroy]
  after_commit :announce_to_followers, on: %i[create update], if: :announce

  def self.announced_by_default?(kind)
    ANNOUNCED_BY_DEFAULT.include?(kind.to_s)
  end

  def display_title
    title.presence || I18n.t("views.job_posts.stages.#{kind}", default: kind.humanize)
  end

  # Until when this stage keeps the post current: an online form until the day after its last date; anything
  # else ANNOUNCEMENT_DAYS after its date (an exam that was held stays listed while the result is awaited)
  def current_until
    return unless event_date

    kind == "online_form" ? event_date + 1.day : event_date + ANNOUNCEMENT_DAYS.days
  end

  # An exam-like stage whose date is to be announced: the post stays open until it's set
  def open_ended?
    event_date.nil? && OPEN_WHILE_UNDATED_KINDS.include?(kind)
  end

  def final?
    kind == "final_result"
  end

  def pdf?
    url.to_s.split("?").first.to_s.downcase.end_with?(".pdf")
  end

  private

  # (A stage created with its own current_since keeps it: see #keep_first_application_window)
  def mark_current
    self.current_since = new_record? ? current_since || Time.current : Time.current
  end

  # Applications reopened: the post's own window (its last date until now) becomes a stage of its own first, so the
  # timeline keeps both windows once the post's last date moves to the new one. It was current back then.
  def keep_first_application_window
    post = job_post
    return unless kind == "online_form" && event_date && post.online_form? && post.deadline_at
    return if event_date <= post.deadline_at.to_date || post.updates.exists?(kind: "online_form")

    post.updates.create!(kind: "online_form", event_date: post.deadline_at.to_date,
                         current_since: post.published_at || post.created_at)
  end

  def recalculate_job_post
    JobPost.find_by(id: job_post_id)&.recalculate_from_stages!
  end

  # The date before this save, so the push can say "10 Sep → 28 Sep" for a postponement
  def announce_to_followers
    previous_date = saved_change_to_event_date.first if !previously_new_record? && saved_change_to_event_date?
    JobPosts::AnnounceStageWorker.perform_async(id, previous_date&.iso8601)
  end
end
