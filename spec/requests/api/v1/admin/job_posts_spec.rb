require "rails_helper"

RSpec.describe "Api::V1::Admin::JobPosts" do
  let(:admin) { create(:user, :super_admin) }
  let(:api_secret) { create(:api_secret, user: admin) }
  let(:headers) { { "api-key" => api_secret.secret, "Accept" => "application/vnd.forem.api-v1+json" } }
  let(:params) do
    { job_post: { title: "SSC CGL 2026", organization_name: "SSC", post_type: "online_form", category: "ssc",
                  deadline_at: 20.days.from_now.to_date.to_s, source_url: "https://ssc.gov.in/cgl-2026" } }
  end

  it "creates a pending post, then updates the same one (by fingerprint)" do
    expect { post api_admin_job_posts_path, params: params, headers: headers }.to change(JobPost, :count).by(1)
    expect(response).to have_http_status(:created)
    job = JobPost.last
    expect(job).to be_status_pending

    params[:job_post][:vacancies] = 14_582
    expect { post api_admin_job_posts_path, params: params, headers: headers }.not_to change(JobPost, :count)
    expect(job.reload.vacancies).to eq(14_582)
  end

  it "refuses people who aren't super admins" do
    other_secret = create(:api_secret, user: create(:user))

    post api_admin_job_posts_path, params: params, headers: headers.merge("api-key" => other_secret.secret)

    expect(response).to have_http_status(:unauthorized)
  end
end
