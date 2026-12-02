namespace :mock_exams do
  desc "Points old attempts' responses at the bank questions and deletes the per-attempt copies " \
       "(dry run unless DRY_RUN=0)"
  task collapse_attempt_copies: :environment do
    dry_run = ENV.fetch("DRY_RUN", "1") != "0"
    copies = MockExamQuestion.where.not(mock_exam_attempt_id: nil).where.not(source_question_id: nil)
    bank_ids = MockExamQuestion.where(id: copies.select(:source_question_id), mock_exam_attempt_id: nil).pluck(:id).to_set
    collapsed = 0
    skipped = 0

    copies.find_each do |copy|
      unless bank_ids.include?(copy.source_question_id)
        skipped += 1 # the bank question was deleted: keep the copy
        next
      end
      collapsed += 1
      next if dry_run

      MockExamQuestion.transaction do
        # rubocop:disable Rails/SkipsModelValidations
        MockExamResponse.where(mock_exam_question_id: copy.id).update_all(mock_exam_question_id: copy.source_question_id)
        # rubocop:enable Rails/SkipsModelValidations
        copy.delete
      end
    end

    puts "#{dry_run ? 'Would collapse' : 'Collapsed'} #{collapsed} copies; kept #{skipped} without a bank question." \
         "#{' Run with DRY_RUN=0 to apply.' if dry_run}"
  end
end
