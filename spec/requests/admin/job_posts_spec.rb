require "rails_helper"

# Admin URLs use the post's slug (JobPost#to_param); old all-digit links still find the post by id
RSpec.describe "Admin::JobPosts" do
  let(:admin) { create(:user, :super_admin) }
  let(:job_post) { create(:job_post, slug: "bpsc-aedo-recruitment-2025", title: "BPSC AEDO Recruitment 2025") }

  before { sign_in(admin) }

  it "opens the edit page by slug" do
    get edit_admin_job_post_path(job_post)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("BPSC AEDO Recruitment 2025")
  end

  it "still opens an old link by numeric id" do
    get "/admin/content_manager/job_posts/#{job_post.id}/edit"

    expect(response).to have_http_status(:ok)
  end

  it "opens the post whose slug starts with digits, not the post with that id" do
    other = create(:job_post, slug: "#{job_post.id}nd-bpsc-cce-2026", title: "BPSC 72nd CCE 2026")

    get edit_admin_job_post_path(other)

    expect(response.body).to include("BPSC 72nd CCE 2026")
    expect(response.body).not_to include("BPSC AEDO Recruitment 2025")
  end

  it "shows (by redirecting to edit), updates, approves, duplicates and deletes by slug" do
    pending_post = create(:job_post, :pending, slug: "ssc-gd-2027")

    get admin_job_post_path(job_post)
    expect(response).to redirect_to(edit_admin_job_post_path(job_post))

    patch admin_job_post_path(job_post), params: { job_post: { title: "BPSC AEDO Recruitment 2026" } }
    expect(job_post.reload.title).to eq("BPSC AEDO Recruitment 2026")
    expect(job_post.slug).to eq("bpsc-aedo-recruitment-2025") # the URL doesn't follow the title

    post approve_admin_job_post_path(pending_post)
    expect(pending_post.reload).to be_status_published

    post duplicate_admin_job_post_path(job_post)
    follow_redirect!
    expect(response).to have_http_status(:ok)

    delete admin_job_post_path(job_post)
    expect(JobPost.exists?(job_post.id)).to be(false)
  end

  it "filters the list by tag and shows each post's tags" do
    %w[bpsc ssc].each { |name| create(:tag, name: name) }
    create(:job_post, tag_list: %w[bpsc], title: "BPSC AEDO 2025")
    create(:job_post, tag_list: %w[ssc], title: "SSC GD 2027")

    get admin_job_posts_path(tag: "#bpsc")

    expect(response.body).to include("BPSC AEDO 2025")
    expect(response.body).not_to include("SSC GD 2027")
  end

  it "refuses tags that don't exist" do
    patch admin_job_post_path(job_post), params: { job_post: { tag_list: "bpsc_exam" } }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.body).to include("bpsc_exam")
  end

  it "lets an admin change the URL on purpose; the old one redirects" do
    patch admin_job_post_path(job_post), params: { job_post: { slug: "bpsc-aedo-2025" } }

    expect(job_post.reload.slug).to eq("bpsc-aedo-2025")
    get "/jobs/bpsc-aedo-recruitment-2025"
    expect(response).to redirect_to("/jobs/bpsc-aedo-2025")
  end

  it "keeps the form on the post's URL when publishing fails, and still finds it there afterwards" do
    draft = create(:job_post, :pending, status: "draft", title: "SSC CGL 2026", slug: nil)
    temporary = draft.slug

    patch admin_job_post_path(draft), params: { commit_status: "published", job_post: { title: "" } }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.body).to include(%(action="#{admin_job_post_path(temporary)}"))

    patch admin_job_post_path(temporary), params: { commit_status: "published", job_post: { title: "SSC CGL 2026" } }

    final = draft.reload.slug
    expect(final).not_to eq(temporary)
    expect(response).to redirect_to(edit_admin_job_post_path(final))
    # A tab opened on the draft (its admin page or "View page") still works
    get edit_admin_job_post_path(temporary)
    expect(response).to have_http_status(:ok)
    get "/jobs/#{temporary}"
    expect(response).to redirect_to("/jobs/#{final}")
  end

  it "checks an uploaded CSV, then imports the good rows as pending jobs" do
    csv = <<~CSV
      title,organization_name,deadline_at
      SSC CGL 2026,Staff Selection Commission,2026-12-31
      ,No title,2026-12-31
    CSV
    file = Rack::Test::UploadedFile.new(StringIO.new(csv), "text/csv", original_filename: "jobs.csv")

    expect { post import_admin_job_posts_path, params: { file: file } }.not_to change(JobPost, :count)
    expect(response.body).to include("1 OK")
    expect(response.body).to include("title is required")

    token = response.body[/name="token" value="(\h+)"/, 1]
    expect { post commit_import_admin_job_posts_path, params: { token: token } }.to change(JobPost, :count).by(1)
    expect(JobPost.last).to have_attributes(title: "SSC CGL 2026", status: "pending")
    expect(response).to redirect_to(admin_job_posts_path(status: "pending"))
  end

  it "asks to upload again when the checked file is gone" do
    post commit_import_admin_job_posts_path, params: { token: "expired" }

    expect(response).to redirect_to(import_admin_job_posts_path)
  end

  it "offers the CSV template" do
    get import_template_admin_job_posts_path

    expect(response.media_type).to eq("text/csv")
    expect(response.body.lines.first).to start_with("title,organization_name")
  end
end
