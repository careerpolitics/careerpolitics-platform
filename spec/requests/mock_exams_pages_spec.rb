require "rails_helper"

RSpec.describe "Mock exam pages", type: :request do
  let(:user) { create(:user) }
  let(:ssc) { create(:tag, name: "ssc") }
  let!(:template) { create(:mock_exam_template, title: "SSC CGL Tier 1", tag: ssc) }

  before do
    create(:mock_exam_question, mock_exam_template: template, pool_set: 1, set_published: true)
  end

  describe "GET /mock_exams" do
    it "lists tests rendered by the server, with the tag and the sets" do
      get mock_exams_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("SSC CGL Tier 1")
      expect(response.body).to include("#ssc")
      expect(response.body).to include("1 set")
    end

    it "filters by exam (tag) and offers to follow it" do
      other = create(:mock_exam_template, title: "UPSC Prelims GS")

      get mock_exams_path(tag: "ssc")

      expect(response.body).to include("SSC CGL Tier 1")
      expect(response.body).not_to include(other.title)
      expect(response.body).to include("Follow #ssc")
    end

    it "shows the attempt in progress with a way back to it" do
      sign_in user
      attempt = create(:mock_exam_attempt, mock_exam_template: template, user: user)

      get mock_exams_path

      expect(response.body).to include("Continue SSC CGL Tier 1")
      expect(response.body).to include(mock_exam_attempt_path(mock_exam_slug: template.slug, id: attempt.id))
    end

    it "links a test to the open recruitment sharing a tag, with the exam's status" do
      job = create(:job_post, :online_form, tag_list: [ssc.name], title: "SSC CGL 2026")

      get mock_exams_path

      expect(response.body).to include(job_post_path(job))
      expect(response.body).to include("job-chip--open")
    end

    it "says which languages a test can be read in" do
      get mock_exams_path

      expect(response.body).to include("English")
    end
  end

  describe "POST /mock_exams/:slug/save" do
    it "bookmarks and removes the bookmark, without notifications" do
      sign_in user

      expect { post save_mock_exam_path(template.slug) }.to change(user.saved_mock_exams, :count).by(1)
      expect { post save_mock_exam_path(template.slug) }.to change(user.saved_mock_exams, :count).by(-1)
    end

    it "needs an account" do
      post save_mock_exam_path(template.slug)

      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe "GET /mock_exams/:slug" do
    it "redirects a URL an admin changed to the current one" do
      template.update!(slug: "ssc-cgl-tier-1")

      get "/mock_exams/#{template.previous_slugs.first}"

      expect(response).to redirect_to("/mock_exams/ssc-cgl-tier-1")
      expect(response).to have_http_status(:moved_permanently)
    end

    it "shows sections and the start button, and no recruitments list" do
      sign_in user
      job = create(:job_post, :online_form, tag_list: [ssc.name], title: "SSC CGL 2026")

      get mock_exam_path(slug: template.slug)

      expect(response.body).to include("General Knowledge")
      expect(response.body).to include("Start test")
      expect(response.body).not_to include("Recruitments for this exam")
      expect(response.body).not_to include(job.title)
      expect(response.body).to include('"@type":"FAQPage"')
    end

    it "offers Resume when an attempt is running" do
      sign_in user
      attempt = create(:mock_exam_attempt, mock_exam_template: template, user: user)

      get mock_exam_path(slug: template.slug)

      expect(response.body).to include("Resume")
      expect(response.body).to include(mock_exam_attempt_path(mock_exam_slug: template.slug, id: attempt.id))
    end
  end
end
