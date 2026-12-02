require "rails_helper"

RSpec.describe "JobPosts", type: :request do
  let(:user) { create(:user) }

  describe "POST /jobs" do
    let(:job_post_params) do
      {
        title: "UP Polytechnic JEECUP Online Form 2026",
        description: "Official notification for JEECUP online form.",
        post_type: "online_form",
        category: "teaching",
        state: "Uttar Pradesh",
        organization_name: "Polytechnic",
        deadline_at: "2026-04-30",
        qualification_levels: %w[10th],
        notification_url: "https://jeecup.admissions.nic.in/notice.pdf",
        link: "/the_cp_team/up-polytechnic-jeecup-online-form-2026-1473"
      }
    end

    it "creates a pending suggestion for the signed-in user" do
      sign_in(user)

      expect do
        post job_posts_path, params: { job_post: job_post_params }
      end.to change(JobPost, :count).by(1)

      created = JobPost.last
      expect(response).to redirect_to(job_posts_path)
      expect(created.user).to eq(user)
      expect(created).to be_status_pending
      expect(created.qualification_levels).to eq(%w[10th])
    end
  end

  describe "POST /jobs rate limit" do
    it "stops a flood of suggestions" do
      sign_in(user)
      allow(Settings::RateLimit).to receive(:job_post_suggestion).and_return(0)
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      params = { job_post: { title: "One", post_type: "online_form", category: "ssc" } }

      post job_posts_path, params: params
      expect { post job_posts_path, params: params }.not_to change(JobPost, :count)
      expect(response).to have_http_status(:too_many_requests)
    end
  end

    describe "PATCH /jobs/:slug" do
    it "sends an author's edit of a published post back to review" do
      job = create(:job_post, user: user)
      sign_in(user)

      patch job_post_path(job), params: { job_post: { link: "https://elsewhere.example/apply" } }

      expect(job.reload).to be_status_pending
    end
  end

  describe "GET /jobs/new" do
    it "shows Result as a post type" do
      sign_in(user)

      get new_job_post_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Result")
    end
  end

  describe "GET /jobs" do
    it "lists open posts linking to their job pages, with an ItemList and no JobPosting" do
      open_post = create(:job_post, :online_form, title: "SSC CGL 2026 Online Form")
      closed = create(:job_post, status: "expired", title: "UP TGT 2026 Online Form")
      pending = create(:job_post, :pending, title: "Not reviewed yet")

      get job_posts_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(job_post_path(open_post))
      expect(response.body).not_to include(closed.title)
      expect(response.body).not_to include(pending.title)
      expect(response.body).to include('"@type":"ItemList"')
      expect(response.body).not_to include('"@type":"JobPosting"')
    end

    it "includes closed posts on request" do
      closed = create(:job_post, status: "expired", title: "UP TGT 2026 Online Form")

      get job_posts_path(closed: 1)

      expect(response.body).to include(closed.title)
    end

    it "filters by type, category, state and qualification" do
      match = create(:job_post, :online_form, category: "banking", state: "Bihar", qualification_levels: %w[graduate],
                                              title: "Bihar Bank Clerk")
      create(:job_post, :online_form, category: "railway", state: "Bihar", title: "Railway Group D")
      create(:job_post, post_type: "admit_card", category: "banking", state: "Bihar", title: "Bank Admit Card")

      get job_posts_path(type: "online_form", category: "banking", state: "Bihar", qualification: "graduate")

      expect(response.body).to include(match.title)
      expect(response.body).not_to include("Railway Group D")
      expect(response.body).not_to include("Bank Admit Card")
    end

    it "shows the Filter button with the number of filters and a removable chip for each" do
      create(:job_post, :online_form, category: "banking", state: "Bihar")

      get job_posts_path(category: "banking", state: "Bihar")

      expect(response.body).to include("data-jobs-filter-open")
      expect(response.body).to include('<span class="jobs-filter-button__count">2</span>')
      expect(response.body).to include("Remove filter: Bihar")
    end

    it "escapes job titles" do
      create(:job_post, title: "<script>alert(1)</script> Clerk")

      get job_posts_path

      expect(response.body).not_to include("<script>alert(1)</script>")
    end
  end

  describe "GET /jobs/:slug" do
    it "shows the job page with JobPosting data for an open online form" do
      job = create(:job_post, :online_form, organization_name: "SSC", salary_min: 25_500, salary_max: 81_100,
                                            state: "Delhi", notification_url: "https://ssc.gov.in/notice.pdf")

      get job_post_path(job)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(job.title)
      expect(response.body).to include("https://ssc.gov.in/notice.pdf")
      expect(response.body).to include('"@type":"JobPosting"')
      expect(response.body).to include('"hiringOrganization":{"@type":"Organization","name":"SSC"}')
      expect(response.body).to include('"validThrough":')
      expect(response.body).to include('"minValue":25500')
      expect(response.body).to include(%(<link rel="canonical" href="#{URL.url(job.path)}">))
    end

    it "has no JobPosting data for results and admit cards" do
      job = create(:job_post, post_type: "admit_card", exam_date: 10.days.from_now.to_date)

      get job_post_path(job)

      expect(response.body).not_to include('"@type":"JobPosting"')
    end

    it "keeps closed posts reachable but out of search results" do
      job = create(:job_post, status: "expired")

      get job_post_path(job)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('<meta name="robots" content="noindex, follow">')
    end

    it "hides posts that aren't public from other people" do
      job = create(:job_post, :pending)

      get job_post_path(job)

      expect(response).to have_http_status(:not_found)
    end

    it "shows a pending post to its author" do
      job = create(:job_post, :pending, user: user)
      sign_in(user)

      get job_post_path(job)

      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /jobs/:slug/save" do
    it "saves and unsaves a job" do
      job = create(:job_post)
      sign_in(user)

      post save_job_post_path(job)
      expect(user.saved_jobs.where(job_post: job)).to exist

      post save_job_post_path(job)
      expect(user.saved_jobs.where(job_post: job)).not_to exist
    end
  end

  describe "admin" do
    let(:admin) { create(:user, :super_admin) }

    before { sign_in(admin) }

    it "creates and publishes a post from the admin form" do
      expect do
        post admin_job_posts_path, params: {
          commit_status: "published",
          job_post: {
            title: "IBPS PO 2026 Online Form", post_type: "online_form", category: "banking",
            deadline_at: 20.days.from_now.to_date.to_s,
            key_dates: [{ label: "Apply online starts", date: "2026-12-01" }]
          }
        }
      end.to change(JobPost, :count).by(1)

      job = JobPost.last
      expect(job).to be_status_published
      expect(job.key_dates).to eq([{ "label" => "Apply online starts", "date" => "2026-12-01" }])
    end

    it "publishes, expires and deletes in bulk" do
      first, second = create_list(:job_post, 2, :pending)

      post bulk_admin_job_posts_path, params: { ids: [first.id, second.id], bulk_action: "publish" }
      expect([first.reload, second.reload]).to all(be_status_published)

      post bulk_admin_job_posts_path, params: { ids: [first.id], bulk_action: "delete" }
      expect(JobPost.exists?(first.id)).to be(false)
    end

    it "duplicates a post as a draft" do
      job = create(:job_post, title: "SSC GD 2026")

      expect { post duplicate_admin_job_post_path(job) }.to change(JobPost, :count).by(1)
      expect(JobPost.last).to have_attributes(title: "SSC GD 2026 (copy)", status: "draft")
    end
  end

  describe "integration with the rest of the site" do
    it "shows the recruitment timeline, the tag follow, practice tests and the share menu on the job page" do
      tag = create(:tag, name: "upsc")
      job = create(:job_post, category: "upsc", title: "UPSC Civil Services 2026")
      allow(JobPosts::NotifySaversWorker).to receive(:perform_async)
      create(:job_post_update, job_post: job, kind: "admit_card", title: "Prelims admit card")
      mock_exam = create(:mock_exam_template, tag: tag, active: true, published: true)

      get job_post_path(job)

      expect(response.body).to include("Prelims admit card")
      expect(response.body).to include("follow-action-button")
      expect(response.body).to include("#upsc")
      expect(response.body).to include("job-share-menu")
      expect(response.body).to include("wa.me")
      expect(response.body).to include(mock_exam.title)
    end

    it "folds the older stages away" do
      job = create(:job_post, :online_form, title: "SSC CGL 2026", deadline_at: 5.days.from_now)
      allow(JobPosts::NotifySaversWorker).to receive(:perform_async)
      create(:job_post_update, job_post: job, kind: "answer_key", title: "Tier 1 answer key", event_date: 30.days.ago.to_date)
      create(:job_post_update, job_post: job, kind: "result", title: "Tier 1 result", event_date: 20.days.ago.to_date)
      create(:job_post_update, job_post: job, kind: "admit_card", title: "Tier 2 admit card",
                               event_date: 10.days.from_now.to_date)

      get job_post_path(job)

      expect(response.body).not_to include("job-next")
      expect(response.body).to match(/Show [0-9] earlier stages?/)
    end

    it "answers the Reading List with 304 when nothing changed" do
      sign_in(user)
      get "/readinglist"
      etag = response.headers["ETag"]
      expect(etag).to be_present

      get "/readinglist", headers: { "If-None-Match" => etag }
      expect(response).to have_http_status(:not_modified)

      create(:saved_job, user: user, job_post: create(:job_post))
      get "/readinglist", headers: { "If-None-Match" => etag }
      expect(response).to have_http_status(:ok)
    end

    it "lists the saved jobs with their PDFs for the app's offline copies" do
      job = create(:job_post, notification_url: "https://ssc.gov.in/notice.pdf")
      create(:saved_job, user: user, job_post: job)
      sign_in(user)

      get "/jobs/saved.json"

      expect(response.parsed_body).to eq([{ "path" => job.path, "title" => job.title, "organization" => job.organization_name,
                                            "pdf_urls" => ["https://ssc.gov.in/notice.pdf"] }])
    end

    it "shows saved jobs in the Reading List" do
      job = create(:job_post, title: "SBI Clerk 2026")
      create(:saved_job, user: user, job_post: job)
      sign_in(user)

      get "/readinglist"

      expect(response.body).to include("SBI Clerk 2026")
    end

    it "offers to follow the category's tag on the list" do
      create(:tag, name: "ssc")
      create(:job_post, category: "ssc")

      get job_posts_path(category: "ssc")

      expect(response.body).to include("Follow #ssc")
    end

    it "lets admins add and remove stages" do
      admin = create(:user, :super_admin)
      job = create(:job_post)
      sign_in(admin)

      expect do
        post admin_job_post_updates_path(job), params: { job_post_update: { kind: "result", event_date: Time.zone.today.to_s } }
      end.to change(JobPostUpdate, :count).by(1)
      expect(job.reload.post_type).to eq("new_update")

      delete admin_job_post_update_path(job, JobPostUpdate.last)
      expect(job.updates.count).to eq(0)
    end
  end
end
