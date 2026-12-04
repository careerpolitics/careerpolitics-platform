require "rails_helper"

RSpec.describe "Tag alerts" do
  let(:user) { create(:user) }
  let!(:tag) { create(:tag, name: "bpsc") }

  it "follows the tag and turns job alerts on in one tap" do
    sign_in user

    post tag_alerts_path(tag: "#BPSC", kind: "jobs"), headers: { "HTTP_REFERER" => "/jobs?tag=bpsc" }

    expect(user.following?(tag)).to be(true)
    expect(user.notification_setting.reload.mobile_job_notifications).to be(true)
    expect(user.notification_setting.mobile_mock_exam_notifications).to be(false)
    expect(response).to redirect_to("/jobs?tag=bpsc")
  end

  it "has the page it returns to ask the Android app for the notification permission, once" do
    sign_in user

    post tag_alerts_path(tag: "bpsc", kind: "jobs"), headers: { "HTTP_REFERER" => "/jobs?tag=bpsc" }
    follow_redirect!

    expect(response.body).to include("AndroidBridge.notificationPermissionMessage")
    expect(response.body).to include('\"kind\":\"jobs\"')

    get "/jobs?tag=bpsc"
    expect(response.body).not_to include("AndroidBridge.notificationPermissionMessage")
  end

  it "turns mock test alerts on, and answers JSON for scripts" do
    sign_in user
    user.follow(tag)

    post tag_alerts_path(tag: "bpsc", kind: "mock_tests", format: :json)

    expect(response.parsed_body).to include("following" => true, "alerts" => true)
    expect(user.notification_setting.reload.mobile_mock_exam_notifications).to be(true)
  end

  it "needs an account" do
    post tag_alerts_path(tag: "bpsc", kind: "jobs")

    expect(response).to redirect_to(new_user_session_path)
  end

  it "refuses an unknown kind" do
    sign_in user

    post tag_alerts_path(tag: "bpsc", kind: "everything")

    expect(response).to have_http_status(:bad_request)
  end
end
