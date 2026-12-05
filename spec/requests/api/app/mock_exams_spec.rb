require "rails_helper"

RSpec.describe "Api::App::MockExams", type: :request do
  let(:user) { create(:user) }
  let(:ssc) { create(:tag, name: "ssc") }
  let!(:template) { create(:mock_exam_template, title: "SSC CGL Tier 1", tag: ssc) }
  let(:app_headers) { { "X-CareerPolitics-App" => "1" } }

  before do
    create(:mock_exam_question, mock_exam_template: template, pool_set: 1, set_published: true)
  end

  def get_tests(params = {}, headers: app_headers)
    get api_app_mock_exams_path, params: params, headers: headers
  end

  it "refuses requests without the app header" do
    get_tests({}, headers: {})

    expect(response).to have_http_status(:forbidden)
  end

  it "lists the same tests as the web list, as cards" do
    get_tests

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body["version"]).to eq(1)
    card = body["tests"].first
    expect(card).to include("path" => mock_exam_path(template.slug), "title" => "SSC CGL Tier 1", "tag" => "ssc",
                            "sets_count" => 1, "sets_text" => "1 set", "running" => nil, "best" => nil, "saved" => false)
    expect(card["meta"].first).to eq("10 questions")
    expect(body["free_tests"]).to be_nil
    expect(body["tabs"].map { |tab| tab["key"] }).to include("all")
  end

  it "filters by exam (tag) and offers its alerts" do
    other = create(:mock_exam_template, title: "UPSC Prelims GS")

    get_tests(tag: "ssc")

    titles = response.parsed_body["tests"].map { |test| test["title"] }
    expect(titles).to include("SSC CGL Tier 1")
    expect(titles).not_to include(other.title)
    expect(response.parsed_body["alerts"]).to include("tag" => "ssc", "kind" => "mock_tests")
  end

  it "has the person's running test to resume, best scores and free tests left" do
    sign_in user
    attempt = create(:mock_exam_attempt, mock_exam_template: template, user: user)
    finished = create(:mock_exam_template, title: "SSC GD Constable")
    create(:mock_exam_attempt, :submitted, mock_exam_template: finished, user: user)

    get_tests(tab: "all")

    body = response.parsed_body
    resume = body["resume"].first
    expect(resume["title"]).to eq("Continue SSC CGL Tier 1")
    expect(resume["path"]).to eq(mock_exam_attempt_path(mock_exam_slug: template.slug, id: attempt.id))
    expect(Time.zone.parse(resume["expires_at"])).to be_within(1.second).of(attempt.expires_at)
    cards = body["tests"].index_by { |test| test["title"] }
    expect(cards["SSC CGL Tier 1"]["running"]).to include("path" => resume["path"])
    expect(cards["SSC GD Constable"]["best"]).to eq("Best 14/20")
    expect(body["free_tests"]).to include("left" => 0, "upgrade_path" => new_subscription_path)
    expect(body["csrf_token"]).to be_present
  end

  it "answers 304 when nothing changed" do
    get_tests
    etag = response.headers["ETag"]

    get_tests({}, headers: app_headers.merge("If-None-Match" => etag))

    expect(response).to have_http_status(:not_modified)
  end
end
