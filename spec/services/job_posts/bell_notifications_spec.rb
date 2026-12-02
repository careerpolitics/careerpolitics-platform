require "rails_helper"

RSpec.describe JobPosts::BellNotifications do
  it "adds one bell notification per person, replaced by the next stage" do
    job = create(:job_post, title: "SBI Clerk 2026")
    user = create(:user)
    allow(JobPosts::NotifySaversWorker).to receive(:perform_async)

    described_class.call(job_post: job, user_ids: [user.id, user.id], action: "job_alert")
    expect(Notification.where(user: user, notifiable: job).count).to eq(1)

    update = create(:job_post_update, job_post: job, kind: "admit_card", title: "Prelims admit card")
    2.times { described_class.call(job_post: job, user_ids: [user.id], action: "job_update", update: update) }
    expect(Notification.where(user: user, notifiable: job, action: "job_update").count).to eq(1)
    expect(Notification.find_by(user: user, action: "job_update").json_data["stage"]["title"]).to eq("Prelims admit card")
  end

  it "shows in the notifications page" do
    job = create(:job_post, title: "SBI Clerk 2026")
    user = create(:user)
    described_class.call(job_post: job, user_ids: [user.id], action: "job_alert")
    sign_in user

    get "/notifications"

    expect(response.body).to include("SBI Clerk 2026")
  end
end
