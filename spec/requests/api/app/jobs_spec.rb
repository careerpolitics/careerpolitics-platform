require "rails_helper"

RSpec.describe "Api::App::Jobs", type: :request do
  let(:user) { create(:user) }
  let(:app_headers) { { "X-CareerPolitics-App" => "1" } }

  def get_jobs(params = {}, headers: app_headers)
    get api_app_jobs_path, params: params, headers: headers
  end

  describe "GET /api/app/jobs" do
    it "refuses requests without the app header" do
      get_jobs({}, headers: {})

      expect(response).to have_http_status(:forbidden)
    end

    it "refuses requests from another site" do
      get_jobs({}, headers: app_headers.merge("Origin" => "https://evil.example"))

      expect(response).to have_http_status(:forbidden)
    end

    it "lists the same jobs as the web list, as cards" do
      job = create(:job_post, :online_form, title: "Bihar Bank Clerk", organization_name: "Bihar Bank", state: "Bihar",
                                            vacancies: 1200)

      get_jobs

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["version"]).to eq(1)
      card = body["jobs"].first
      expect(card).to include("path" => job.path, "title" => "Bihar Bank Clerk", "organization" => "Bihar Bank",
                              "logo_text" => "BB", "saved" => false, "new" => true)
      expect(card["status"]).to eq("text" => "Open", "kind" => "open")
      expect(card["meta"]).to include("1,200 posts", "Bihar")
      expect(card["days_left"]).to eq(20)
      expect(body["tabs"].map { |tab| tab["key"] }).to include("all", "online_form")
      expect(body["signed_in"]).to be(false)
      expect(body).not_to have_key("csrf_token")
    end

    it "applies the web list's filters" do
      %w[banking railway].each { |name| create(:tag, name: name) }
      create(:job_post, :online_form, tag_list: %w[banking], state: "Bihar", title: "Bihar Bank Clerk")
      create(:job_post, :online_form, tag_list: %w[railway], state: "Bihar", title: "Railway Group D")

      get_jobs(tag: "banking", state: "Bihar")

      expect(response.parsed_body["jobs"].map { |job| job["title"] }).to eq(["Bihar Bank Clerk"])
      expect(response.parsed_body["alerts"]).to include("tag" => "banking", "kind" => "jobs", "on" => false)
    end

    it "pages by cursor" do
      create_list(:job_post, JobPostsListing::PER_PAGE + 1, :online_form)

      get_jobs
      first = response.parsed_body
      expect(first["jobs"].size).to eq(JobPostsListing::PER_PAGE)
      expect(first["next_cursor"]).to eq("2")

      get_jobs(cursor: first["next_cursor"])
      second = response.parsed_body
      expect(second["jobs"].size).to eq(1)
      expect(second["next_cursor"]).to be_nil
      expect(second["jobs"].first["id"]).not_to be_in(first["jobs"].map { |job| job["id"] })
    end

    it "has the For you tab, saved jobs and a CSRF token for the person signed in" do
      bpsc = create(:tag, name: "bpsc")
      create(:tag, name: "ssc")
      mine = create(:job_post, tag_list: %w[bpsc], title: "BPSC AEDO 2025")
      create(:job_post, tag_list: %w[ssc], title: "SSC GD 2027")
      create(:saved_job, user: user, job_post: mine)
      user.follow(bpsc)
      sign_in(user)

      get_jobs(filter: "following")

      body = response.parsed_body
      expect(body["jobs"].map { |job| job["title"] }).to eq(["BPSC AEDO 2025"])
      expect(body["jobs"].first["saved"]).to be(true)
      expect(body["tabs"].find { |tab| tab["key"] == "for_you" }).to include("count" => 1, "selected" => true)
      expect(body["csrf_token"]).to be_present
      expect(response.headers["Cache-Control"]).to include("private")
    end

    it "answers 304 when nothing changed, and the list again after a save" do
      job = create(:job_post, :online_form)
      sign_in(user)

      get_jobs
      etag = response.headers["ETag"]
      expect(etag).to be_present

      get_jobs({}, headers: app_headers.merge("If-None-Match" => etag))
      expect(response).to have_http_status(:not_modified)

      create(:saved_job, user: user, job_post: job)
      get_jobs({}, headers: app_headers.merge("If-None-Match" => etag))
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["jobs"].first["saved"]).to be(true)
    end
  end

  describe "GET /api/app/jobs/filters" do
    it "has the types, qualifications, and the tags and states of open jobs with their counts" do
      create(:tag, name: "banking")
      create_list(:job_post, 2, :online_form, tag_list: %w[banking], state: "Bihar")

      get filters_api_app_jobs_path, headers: app_headers

      body = response.parsed_body
      expect(body["tags"]).to include("name" => "banking", "count" => 2)
      expect(body["states"]).to eq([{ "name" => "Bihar", "count" => 2 }])
      expect(body["types"].map { |type| type["value"] }).to eq(JobPost::POST_TYPES.values)
      expect(body["qualifications"].map { |level| level["value"] }).to eq(JobPost::QUALIFICATION_LEVELS)
    end
  end
end
