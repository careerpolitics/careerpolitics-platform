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
          fingerprint = attributes.delete("source_fingerprint").presence || fingerprint_for(attributes)

          job_post = JobPost.find_by(source_fingerprint: fingerprint)
          created = job_post.nil?
          job_post ||= JobPost.new(status: "pending", user: @user, source_fingerprint: fingerprint)
          job_post.assign_attributes(attributes)
          job_post.save!

          audit!(slug: created ? :job_post_imported : :job_post_import_updated,
                 data: { job_post_id: job_post.id, fingerprint: fingerprint })
          render json: { id: job_post.id, status: job_post.status, created: created, path: job_post.path,
                         tags: job_post.tag_names },
                 status: created ? :created : :ok
        end

        private

        def fingerprint_for(attributes)
          basis = attributes["source_url"].presence ||
                  [attributes["title"], attributes["organization_name"], attributes["deadline_at"]].join("|")
          Digest::SHA256.hexdigest(basis.to_s.downcase.squish)[0, 32]
        end
      end
    end
  end
end
