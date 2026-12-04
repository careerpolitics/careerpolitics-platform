module MockExams
  # A mock test reached people who follow its tags: a new set was published ([set_number]), or the test itself was
  # published with sets already in it ([set_number] nil, MockExamTemplate#announce_new_test). One push each to the
  # followers of any of its tags who turned mock test alerts on (mobile_mock_exam_notifications, off by default),
  # under the shared daily limit for pushes from follows. Once per set / test.
  class NotifyNewSetWorker
    include Sidekiq::Job

    sidekiq_options queue: :medium_priority, retry: 3

    def perform(template_id, set_number = nil)
      template = MockExamTemplate.active_published.find_by(id: template_id)
      return unless template && template.tag_names.any?
      return unless Rails.cache.write("mock_new_set/#{template.id}/#{set_number || 'test'}", 1, expires_in: 30.days,
                                                                                               unless_exist: true)

      PushNotifications::FollowerPush.call(
        follower_ids: Follows::TagAudience.call(tag_names: template.tag_names),
        preference_key: :mobile_mock_exam_notifications,
        payload_builder: payload(template, set_number),
      )
    end

    private

    def payload(template, set_number)
      scope = "services.notifications.push_notifications.mock_exam"
      PushNotifications::Payload::SimplePayload.new(
        :mock_exam_new_set,
        title: I18n.t(set_number ? "new_set_title" : "new_test_title", scope: scope, tag: template.tag_names.first),
        body: I18n.t("new_set_body", scope: scope, title: template.title, questions: template.total_questions,
                                     minutes: template.total_duration.in_minutes.round),
        path: "/mock_exams/#{template.slug}", target_type: "MockExamTemplate", target_id: template.id,
        group_key: "mock_exam_#{template.id}",
      )
    end
  end
end
