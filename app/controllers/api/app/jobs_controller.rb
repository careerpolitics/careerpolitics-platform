module Api
  module App
    # The app's native Jobs list: exactly the web list (JobPostsListing: the same query, tabs, filters, sections),
    # as JSON. Filters are the web list's URL parameters (type, q, tag, state, qualification, closing, closed,
    # filter=following); pages come by [cursor] (from the previous page's next_cursor).
    #
    # Saving a job is the site's POST /jobs/:slug/save, "Get alerts for #tag" its POST /tag_alerts, both with the
    # response's csrf_token (signed in).
    class JobsController < BaseController
      include JobPostsListing

      def index
        params[:page] = params[:cursor].to_i if params[:cursor].present?
        return if unchanged_since_last_time?(
          JobPosts::ListingQuery.filters_from(params), params[:page].to_i,
          JobPost.maximum(:updated_at), JobPostUpdate.maximum(:updated_at),
          *person_parts
        )

        load_job_listing
      end

      # The filter sheet's choices: types, the tags and states that have open jobs (with their counts), qualifications
      def filters
        return if unchanged_since_last_time?(JobPost.maximum(:updated_at))

        @tag_counts = job_tag_counts.first(100)
        @state_counts = JobPost.available.where.not(state: [nil, ""]).group(:state).count
      end

      private

      # What only this person sees: saved jobs, followed tags ("For you", alerts), push settings
      def person_parts
        return [] unless current_user

        [current_user.saved_jobs.count, current_user.saved_jobs.maximum(:updated_at),
         current_user.cached_followed_tag_names, current_user.notification_setting&.updated_at]
      end
    end
  end
end
