require "rails_helper"
require "swagger_helper"

# rubocop:disable RSpec/EmptyExampleGroup
# rubocop:disable RSpec/VariableName

RSpec.describe "Api::V1::Docs::JobPosts" do
  let(:admin) { create(:user, :super_admin) }
  let(:admin_api_secret) { create(:api_secret, user: admin) }

  before do
    create(:tag, name: "bpsc")
    create(:tag, name: "bihar")
  end

  describe "POST /api/admin/job_posts" do
    path "/api/admin/job_posts" do
      post "Import a job post" do
        tags "job posts"
        description(<<~DESCRIBE.strip)
          Create or update a job post from an importer. Requires a super admin API key.

          The post is matched by `source_fingerprint` (given, or worked out from the source URL, or from the title,
          organisation and last date). A new post lands as **pending** in the admin review queue, so the `path` returned
          is its temporary URL; the final URL is assigned when an admin publishes it. An existing post is updated and
          keeps its status.

          `tag_list`: up to 4 **existing** tags, the primary first, as a comma-separated string or an array
          (e.g. `bpsc, bihar, teaching, psc`). Unknown tags are refused (422). There is no `category` any more.
        DESCRIBE
        operationId "importJobPost"
        consumes "application/json"
        produces "application/json"
        parameter name: :job_post_params,
                  in: :body,
                  description: "The job post.",
                  schema: {
                    type: :object,
                    required: %w[job_post],
                    properties: {
                      job_post: {
                        type: :object,
                        required: %w[title],
                        properties: {
                          title: { type: :string, example: "BPSC AEDO Recruitment 2026" },
                          post_type: { type: :string, enum: JobPost::POST_TYPES.values },
                          tag_list: {
                            oneOf: [{ type: :string }, { type: :array, items: { type: :string }, maxItems: 4 }],
                            example: "bpsc, bihar"
                          },
                          state: { type: :string, enum: JobPost::STATES },
                          organization_name: { type: :string },
                          department: { type: :string },
                          location: { type: :string },
                          deadline_at: { type: :string, format: :date },
                          exam_date: { type: :string, format: :date },
                          vacancies: { type: :integer },
                          qualification: { type: :string },
                          qualification_levels: { type: :array, items: { type: :string, enum: JobPost::QUALIFICATION_LEVELS } },
                          key_dates: {
                            type: :array,
                            items: { type: :object, properties: { label: { type: :string }, date: { type: :string, format: :date } } }
                          },
                          apply_url: { type: :string, format: :uri },
                          notification_url: { type: :string, format: :uri },
                          official_website: { type: :string, format: :uri },
                          source_name: { type: :string },
                          source_url: { type: :string, format: :uri },
                          source_fingerprint: { type: :string },
                          application_fee: { type: :string },
                          age_min: { type: :integer },
                          age_max: { type: :integer },
                          salary_min: { type: :integer },
                          salary_max: { type: :integer }
                        }
                      }
                    }
                  }

        response "201", "Job post created (pending review)" do
          let(:"api-key") { admin_api_secret.secret }
          let(:job_post_params) do
            { job_post: { title: "BPSC AEDO Recruitment 2026", post_type: "online_form", tag_list: "bpsc, bihar",
                          organization_name: "Bihar Public Service Commission",
                          deadline_at: 20.days.from_now.to_date.iso8601, source_url: "https://bpsc.bihar.gov.in/aedo" } }
          end
          schema type: :object,
                 properties: {
                   id: { type: :integer },
                   status: { type: :string, example: "pending" },
                   created: { type: :boolean },
                   path: { type: :string, example: "/jobs/bpsc-aedo-recruitment-2026-temp-slug-3f9a2c1b" },
                   tags: { type: :array, items: { type: :string } }
                 }
          add_examples

          run_test!
        end

        response "422", "Unknown tags or invalid data" do
          let(:"api-key") { admin_api_secret.secret }
          let(:job_post_params) { { job_post: { title: "BPSC AEDO Recruitment 2026", tag_list: "bpsc_exam" } } }
          add_examples

          run_test!
        end

        response "401", "Not a super admin" do
          let(:"api-key") { create(:api_secret, user: create(:user)).secret }
          let(:job_post_params) { { job_post: { title: "BPSC AEDO Recruitment 2026" } } }
          add_examples

          run_test!
        end
      end
    end
  end
end

# rubocop:enable RSpec/VariableName
# rubocop:enable RSpec/EmptyExampleGroup
