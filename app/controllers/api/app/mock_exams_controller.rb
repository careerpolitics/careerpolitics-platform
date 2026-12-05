module Api
  module App
    # The app's native Mock tests list: exactly the web list (MockExamsListing: the same tabs and filters), as JSON,
    # with the person's running tests ("Resume"), best scores and free tests left. Filters are the web list's URL
    # parameters (tab, tag, difficulty, fresh); pages come by [cursor]. The test page and taking a test stay web.
    #
    # Bookmarking is the site's POST /mock_exams/:slug/save, "Get alerts for #tag" its POST /tag_alerts, both with
    # the response's csrf_token (signed in).
    class MockExamsController < BaseController
      include MockExamsListing

      # Running tests shown above the list (the web shows the same two)
      RESUME_SHOWN = 2

      def index
        params[:page] = params[:cursor].to_i if params[:cursor].present?
        filters = params.slice(:tab, :tag, :difficulty, :fresh).permit(:tab, :tag, :difficulty, :fresh).to_h
        # New sets and the "taken" counts show within the hour (the ETag changes every hour)
        return if unchanged_since_last_time?(filters, params[:page].to_i, MockExamTemplate.maximum(:updated_at), *person_parts)

        load_listing
        @resume = @running.first(RESUME_SHOWN).map do |attempt|
          [attempt, attempt.mock_exam_responses.where.not(selected_option_key: nil).count]
        end
      end

      private

      # What only this person sees: attempts (best scores, running tests, free tests left), bookmarks, followed tags,
      # push settings, CP++
      def person_parts
        return [] unless current_user

        [current_user.mock_exam_attempts.maximum(:updated_at), current_user.mock_exam_attempts.count,
         current_user.saved_mock_exams.count, current_user.cached_followed_tag_names,
         current_user.notification_setting&.updated_at, current_user.cached_base_subscriber?, Time.zone.today]
      end
    end
  end
end
