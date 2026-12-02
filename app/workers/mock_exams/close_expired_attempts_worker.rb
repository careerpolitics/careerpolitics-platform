module MockExams
  # Ends attempts whose time ran out without a submit (the page was closed): they're scored, counted in the stats
  # and no longer "in progress"
  class CloseExpiredAttemptsWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: 3, lock: :until_executed

    def perform
      MockExamAttempt.in_progress
        .where(expires_at: ...(Time.current - MockExamAttempt::ANSWER_GRACE))
        .includes(:mock_exam_template)
        .find_each(&:close_if_expired!)
    end
  end
end
