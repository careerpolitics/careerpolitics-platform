module MockExams
  # Every few minutes: refreshes the stats of tests with attempts submitted since their last refresh (instead of a
  # full refresh on every submit, which piles up at the end of a busy test)
  class RefreshStaleStatsWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: false, lock: :until_executed

    def perform
      MockExamTemplate.where(<<~SQL.squish).pluck(:id).each { |id| RefreshTemplateStatsWorker.perform_async(id) }
        EXISTS (
          SELECT 1 FROM mock_exam_attempts a
          LEFT JOIN mock_exam_template_stats s ON s.mock_exam_template_id = a.mock_exam_template_id
          WHERE a.mock_exam_template_id = mock_exam_templates.id
            AND a.status IN (1, 2)
            AND a.submitted_at > COALESCE(s.last_refreshed_at, 'epoch'::timestamp)
        )
      SQL
    end
  end
end
