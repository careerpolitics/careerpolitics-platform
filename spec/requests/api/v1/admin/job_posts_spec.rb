require "rails_helper"

RSpec.describe "Api::V1::Admin::JobPosts" do
  let(:admin) { create(:user, :super_admin) }
  let(:api_secret) { create(:api_secret, user: admin) }
  let(:headers) { { "api-key" => api_secret.secret, "Accept" => "application/vnd.forem.api-v1+json" } }
  let(:params) do
    { job_post: { title: "SSC CGL 2026", organization_name: "SSC", post_type: "online_form", tag_list: "ssc, cgl",
                  deadline_at: 20.days.from_now.to_date.to_s, source_url: "https://ssc.gov.in/cgl-2026" } }
  end

  before do
    create(:tag, name: "ssc")
    create(:tag, name: "cgl")
  end

  it "creates a pending post with its tags and a temporary URL, then updates the same one (by fingerprint)" do
    expect { post api_admin_job_posts_path, params: params, headers: headers }.to change(JobPost, :count).by(1)
    expect(response).to have_http_status(:created)
    job = JobPost.last
    expect(job).to be_status_pending
    expect(job.tag_names).to eq(%w[ssc cgl])
    expect(response.parsed_body).to include("tags" => %w[ssc cgl], "path" => job.path)
    expect(job).to be_temporary_slug

    params[:job_post][:vacancies] = 14_582
    expect { post api_admin_job_posts_path, params: params, headers: headers }.not_to change(JobPost, :count)
    expect(job.reload.vacancies).to eq(14_582)
  end

  it "accepts tags as an array, and refuses tags that don't exist" do
    params[:job_post][:tag_list] = %w[ssc]
    post api_admin_job_posts_path, params: params, headers: headers
    expect(JobPost.last.tag_names).to eq(%w[ssc])

    params[:job_post][:tag_list] = "ssc_exam"
    params[:job_post][:source_url] = "https://ssc.gov.in/other"
    post api_admin_job_posts_path, params: params, headers: headers
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "refuses people who aren't super admins" do
    other_secret = create(:api_secret, user: create(:user))

    post api_admin_job_posts_path, params: params, headers: headers.merge("api-key" => other_secret.secret)

    expect(response).to have_http_status(:unauthorized)
  end
end
