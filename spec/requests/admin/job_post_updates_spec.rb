require "rails_helper"

RSpec.describe "Admin::JobPostUpdates" do
  let(:admin) { create(:user, :super_admin) }
  let(:job_post) { create(:job_post, slug: "72nd-bpsc-cce-2026", title: "BPSC 72nd CCE 2026") }

  before do
    sign_in(admin)
    allow(JobPosts::AnnounceStageWorker).to receive(:perform_async)
  end

  it "adds a stage by the post's slug, even one that starts with digits" do
    expect do
      post admin_job_post_updates_path(job_post), params: { job_post_update: { kind: "exam", title: "Prelims exam",
                                                                               event_date: 10.days.from_now.to_date.to_s } }
    end.to change(job_post.updates, :count).by(1)

    expect(response).to redirect_to(edit_admin_job_post_path(job_post, anchor: "stages"))
    expect(JobPosts::AnnounceStageWorker).not_to have_received(:perform_async)
  end

  it "announces a stage to the tag's followers when Announce is ticked" do
    post admin_job_post_updates_path(job_post), params: { job_post_update: { kind: "admit_card", announce: "1" } }

    expect(JobPosts::AnnounceStageWorker).to have_received(:perform_async).with(JobPostUpdate.last.id, nil)
  end

  it "edits a postponed exam: a new date, then to be announced, then a date again" do
    exam = create(:job_post_update, job_post: job_post, kind: "exam", title: "Prelims exam",
                                    event_date: 10.days.from_now.to_date)

    get edit_admin_job_post_update_path(job_post, exam)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("is replaced and not kept")

    patch admin_job_post_update_path(job_post, exam),
          params: { job_post_update: { event_date: 28.days.from_now.to_date.to_s, notes: "Postponed" } }
    expect(exam.reload.event_date).to eq(28.days.from_now.to_date)

    patch admin_job_post_update_path(job_post, exam),
          params: { job_post_update: { date_to_be_announced: "1", notes: "Postponed again; new date awaited" } }
    expect(exam.reload.event_date).to be_nil
    expect(job_post.reload.expires_at).to be_nil
    expect(job_post.display_status).to eq(:tba)

    patch admin_job_post_update_path(job_post, exam),
          params: { job_post_update: { event_date: 40.days.from_now.to_date.to_s } }
    expect(job_post.reload.display_status).to eq(:exam)
  end

  it "deletes a stage and works the post out again" do
    create(:job_post_update, job_post: job_post, kind: "admit_card", event_date: 5.days.from_now.to_date)
    result = Timecop.travel(1.minute.from_now) do
      create(:job_post_update, job_post: job_post, kind: "result", event_date: Time.zone.today)
    end

    delete admin_job_post_update_path(job_post, result)

    expect(job_post.reload.post_type).to eq("admit_card")
  end
end
