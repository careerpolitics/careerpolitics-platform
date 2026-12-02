class MockExamAttempt < ApplicationRecord
  # Answers that arrive a little after the end still count (network delay, a phone waking up)
  ANSWER_GRACE = 2.minutes

  belongs_to :mock_exam_template
  belongs_to :user

  # One response per question, created when the attempt starts, in the order of the test
  has_many :mock_exam_responses, dependent: :destroy
  # The questions come from the bank (the template's sets)
  has_many :mock_exam_questions, through: :mock_exam_responses
  # Attempts started before the question bank have their own copies (rake mock_exams:collapse_attempt_copies)
  has_many :copied_questions, class_name: "MockExamQuestion", dependent: :destroy

  enum :status, { in_progress: 0, submitted: 1, timed_out: 2, abandoned: 3 }

  validates :started_at, presence: true
  validates :expires_at, presence: true
  scope :submitted_or_timed_out, -> { where(status: %i[submitted timed_out]) }
  scope :for_template, ->(template) { where(mock_exam_template: template) }
  # Each person's first attempt of a set: the leaderboard and percentiles (a retake already knows the answers)
  scope :ranked, -> { where(ranked: true) }

  def expired?
    return false if expires_at.blank?

    now = Time.current
    now > expires_at || (sectional? && last_section? && section_ends_at.present? && now > section_ends_at)
  end

  def time_remaining_seconds
    return 0 if !in_progress? || expired?

    if sectional? && section_ends_at
      later_sections = mock_exam_template.section_durations.drop(section_index + 1).sum
      [(section_ends_at - Time.current).to_i, 0].max + later_sections.to_i
    else
      [(expires_at - Time.current).to_i, 0].max
    end
  end

  def total_questions
    mock_exam_template.total_questions
  end

  # The responses (with their questions) in the order of the test
  def ordered_responses
    mock_exam_responses.includes(:mock_exam_question).sort_by do |response|
      [response.position || response.mock_exam_question.position, response.id]
    end
  end

  def ordered_questions
    ordered_responses.map(&:mock_exam_question)
  end

  # ---- timing

  def sectional?
    mock_exam_template.sectional_timing?
  end

  def last_section?
    section_index >= mock_exam_template.section_durations.size - 1
  end

  # When answers stop being accepted: the end of the current section, or of the test
  def deadline
    sectional? && section_ends_at ? [section_ends_at, expires_at].min : expires_at
  end

  def section_time_remaining_seconds
    return unless sectional? && section_ends_at && in_progress?

    [(section_ends_at - Time.current).to_i, 0].max
  end

  # Whether an answer to [question] is accepted now: the attempt is open and within its time (plus a grace period).
  # Timed sections: the current section, or the one just closed within the grace period; a question of a later
  # section first moves the attempt on if that section's time has come (the page may be ahead of the server).
  def accepting_answer_for?(question)
    return false unless in_progress?
    return Time.current <= expires_at + ANSWER_GRACE unless sectional? && section_ends_at

    index = mock_exam_template.section_index_for(question.section_name)
    return Time.current <= expires_at + ANSWER_GRACE if index.nil?

    sync_section! if index > section_index
    if index == section_index
      Time.current <= section_ends_at + ANSWER_GRACE
    else
      index == section_index - 1 && Time.current <= current_section_started_at + ANSWER_GRACE
    end
  end

  # Timed sections: when the current section started (moving on early starts it then)
  def current_section_started_at
    section_ends_at - mock_exam_template.section_durations[section_index]
  end

  # Timed sections: moves past sections whose time is up (the page may have been closed meanwhile)
  def sync_section!
    return unless in_progress? && sectional? && section_ends_at

    durations = mock_exam_template.section_durations
    moved = false
    while Time.current > section_ends_at && section_index < durations.size - 1
      self.section_index += 1
      self.section_ends_at += durations[section_index]
      moved = true
    end
    save! if moved
  end

  # Timed sections: the person finishes the current section early
  def advance_section!
    return false if !in_progress? || !sectional? || last_section?

    next_index = section_index + 1
    update!(section_index: next_index, section_ends_at: Time.current + mock_exam_template.section_durations[next_index])
  end

  # Ends an attempt whose time ran out without a submit: scored with the answers saved so far. [grace]: from a page
  # request, wait until answers sent in the grace period could have arrived. Locked: a parallel close or submit
  # scores it once. Returns whether it was closed (here).
  def close_if_expired!(grace: false)
    return false unless in_progress? && expired?
    return false if grace && Time.current <= deadline + ANSWER_GRACE

    closed = self.class.transaction do
      lock!
      next false unless in_progress?

      sync_section!
      update!(status: :timed_out, submitted_at: deadline)
      true
    end
    MockExams::ScoringService.new(self).call if closed
    closed
  end
end
