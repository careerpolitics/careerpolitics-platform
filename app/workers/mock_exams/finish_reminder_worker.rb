module MockExams
  # Every 10 minutes: one reminder per attempt when someone left a test with plenty of time left (no answer for
  # IDLE minutes, at least MIN_LEFT minutes to go)
  class FinishReminderWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: false, lock: :until_executed

    IDLE = 15.minutes
    MIN_LEFT = 10.minutes

    def perform
      now = Time.current
      MockExamAttempt.in_progress
        .where(expires_at: (now + MIN_LEFT)..)
        .where(started_at: ..(now - IDLE))
        .where(<<~SQL.squish, now - IDLE)
          NOT EXISTS (SELECT 1 FROM mock_exam_responses r
                      WHERE r.mock_exam_attempt_id = mock_exam_attempts.id AND r.updated_at > ?)
        SQL
        .includes(:mock_exam_template)
        .find_each { |attempt| remind(attempt) }
    end

    private

    def remind(attempt)
      return unless Rails.cache.write("mock_finish_reminder/#{attempt.id}", 1, expires_in: 1.day, unless_exist: true)

      template = attempt.mock_exam_template
      answered = attempt.mock_exam_responses.where.not(selected_option_key: nil).count
      PushNotifications::UnifiedNotifier.call(
        user_ids: [attempt.user_id],
        payload_builder: PushNotifications::Payload::SimplePayload.new(
          :mock_exam_finish,
          title: I18n.t("services.notifications.push_notifications.mock_exam.finish_title",
                        minutes: (attempt.time_remaining_seconds / 60.0).floor),
          body: I18n.t("services.notifications.push_notifications.mock_exam.finish_body",
                       title: template.title, answered: answered, total: attempt.total_questions),
          path: "/mock_exams/#{template.slug}/attempts/#{attempt.id}", target_type: "MockExamAttempt",
          target_id: attempt.id, group_key: "mock_attempt_#{attempt.id}",
        ),
        # About the person's own attempt: not behind the opt-in for new tests (the Android "Mock tests" channel mutes it)
        preference_key: nil,
      )
    end
  end
end
