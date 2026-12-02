module MockExams
  # An admin published a set: tell the people who follow the test's tag (once per set)
  class NotifyNewSetWorker
    include Sidekiq::Job

    sidekiq_options queue: :medium_priority, retry: 3

    def perform(template_id, set_number)
      template = MockExamTemplate.active_published.includes(:tag).find_by(id: template_id)
      return unless template&.tag
      return unless Rails.cache.write("mock_new_set/#{template.id}/#{set_number}", 1, expires_in: 30.days, unless_exist: true)

      follower_ids = Follow.where(followable_id: template.tag.id, followable_type: %w[ActsAsTaggableOn::Tag Tag],
                                  follower_type: "User").distinct.pluck(:follower_id)
      return if follower_ids.empty?

      PushNotifications::UnifiedNotifier.call(
        user_ids: follower_ids,
        payload_builder: PushNotifications::Payload::SimplePayload.new(
          :mock_exam_new_set,
          title: I18n.t("services.notifications.push_notifications.mock_exam.new_set_title", tag: template.tag.name),
          body: I18n.t("services.notifications.push_notifications.mock_exam.new_set_body",
                       title: template.title, questions: template.total_questions,
                       minutes: template.total_duration.in_minutes.round),
          path: "/mock_exams/#{template.slug}", target_type: "MockExamTemplate", target_id: template.id,
          group_key: "mock_exam_#{template.id}",
        ),
        preference_key: :mobile_mock_exam_notifications,
      )
    end
  end
end
