module Api
  module V1
    module Admin
      # POST /api/admin/job_posts (super admin API key): job posts from an importer. Upserted by
      # source_fingerprint (given, or worked out from the source URL / title, organisation and last date); new ones
      # land as pending in the admin review queue; an existing one is updated and keeps its status.
      # tag_list: up to 4 existing tags (a comma-separated string or an array), the primary first. A new post is
      # pending, so the path returned is its temporary URL; the final one is assigned when an admin publishes it.
      class JobPostsController < BaseController
        include TagListParam

        PERMITTED = [
          :title, :description, :post_type, :tag_list, :state, :organization_name, :department, :location,
          :deadline_at, :exam_date, :vacancies, :qualification, :apply_url, :notification_url, :official_website,
          :source_name, :source_url, :source_fingerprint, :application_fee, :age_min, :age_max, :salary_min,
          :salary_max, { tag_list: [], qualification_levels: [], key_dates: %i[label date] }
        ].freeze

        def create
          attributes = params.require(:job_post).permit(PERMITTED).to_h
          attributes["key_dates"] = Array(attributes["key_dates"]).map(&:to_h) if attributes.key?("key_dates")
          attributes["tag_list"] = parse_tag_list(attributes["tag_list"]) if attributes.key?("tag_list")

          result = JobPosts::Upsert.call(attributes, user: @user)
          job_post = result.job_post

          audit!(slug: result.created ? :job_post_imported : :job_post_import_updated,
                 data: { job_post_id: job_post.id, fingerprint: result.fingerprint })
          render json: { id: job_post.id, status: job_post.status, created: result.created, path: job_post.path,
                         tags: job_post.tag_names },
                 status: result.created ? :created : :ok
        end
      end
    end
  end
end
