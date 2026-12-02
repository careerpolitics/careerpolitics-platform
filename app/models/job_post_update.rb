# One stage of a recruitment after its first notice (admit card, exam, answer key, result, interview,
# document verification, medical, final result…). The job page shows them as a timeline; adding one updates
# the post's current stage, keeps it listed while something is current, and notifies the people who saved it.
class JobPostUpdate < ApplicationRecord
  KINDS = %w[
    notification online_form admit_card exam answer_key result interview document_verification medical
    final_result other
  ].freeze

  # Stages that happen on a date (the post stays current until the day after); the others are announcements
  # that stay current for ANNOUNCEMENT_DAYS
  EVENT_KINDS = %w[online_form admit_card exam interview document_verification medical].freeze
  ANNOUNCEMENT_DAYS = 30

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

  validates :kind, inclusion: { in: KINDS }
  validates :url, format: { with: %r{\Ahttps?://\S+\z} }, allow_blank: true
  validates :title, length: { maximum: 200 }

  scope :timeline, -> { order(Arel.sql("event_date IS NULL, event_date"), :position, :id) }

  after_create_commit :apply_to_job_post

  def display_title
    title.presence || I18n.t("views.job_posts.stages.#{kind}", default: kind.humanize)
  end

  # Until when this stage keeps the post current
  def current_until
    return unless event_date

    EVENT_KINDS.include?(kind) ? event_date + 1.day : event_date + ANNOUNCEMENT_DAYS.days
  end

  def final?
    kind == "final_result"
  end

  def pdf?
    url.to_s.split("?").first.to_s.downcase.end_with?(".pdf")
  end

  private

  def apply_to_job_post
    job_post.stage_added!(self)
    JobPosts::NotifySaversWorker.perform_async(id) if job_post.available?
  end
end
