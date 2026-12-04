require "rails_helper"

RSpec.describe "Admin mock exam templates", type: :request do
  let(:admin) { create(:user, :super_admin) }
  let(:template) { create(:mock_exam_template) }

  before do
    sign_in admin
    # The checked file waits in the cache between "Check file" and "Import" (the test cache is a null store)
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
  end

  it "saves the sections from the table rows, skipping empty rows" do
    patch admin_mock_exam_template_path(template), params: {
      mock_exam_template: {
        title: template.title,
        sections: [
          { name: "Reasoning", count: "25", topics: "Series, Coding", type: "reasoning", duration_minutes: "20" },
          { name: "Quant", count: "25", topics: "", type: "maths", duration_minutes: "20" },
          { name: "", count: "", topics: "", type: "knowledge", duration_minutes: "" },
        ]
      }
    }

    template.reload
    expect(template.sections_config).to eq([
                                             { "name" => "Reasoning", "count" => 25, "type" => "reasoning",
                                               "topics" => %w[Series Coding], "duration_minutes" => 20 },
                                             { "name" => "Quant", "count" => 25, "type" => "maths", "duration_minutes" => 20 },
                                           ])
    expect(template.duration_minutes).to eq(40) # timed sections: their total
  end

  it "saves up to 4 tags, the first being the test's tag" do
    %w[bpsc psc].each { |name| create(:tag, name: name) }

    patch admin_mock_exam_template_path(template), params: { mock_exam_template: { title: template.title, tag_list: "#BPSC, psc" } }

    template.reload
    expect(template.tag_names).to eq(%w[bpsc psc])
    expect(template.tag.name).to eq("bpsc")
  end

  it "checks an uploaded CSV, then imports the good rows as an unpublished set" do
    csv = <<~CSV
      section,question,question_hi,a,b,c,d,answer,explanation,explanation_hi,topics,difficulty
      General Knowledge,Capital of India?,,Delhi,Mumbai,Pune,Agra,A,,,,
      General Knowledge,Bad row,,A,B,C,D,Z,,,,
    CSV
    file = Rack::Test::UploadedFile.new(StringIO.new(csv), "text/csv", original_filename: "questions.csv")

    expect do
      post import_questions_admin_mock_exam_template_path(template), params: { file: file }
    end.not_to change(MockExamQuestion, :count)
    expect(response.body).to include("1 OK")
    expect(response.body).to include("Answer &quot;Z&quot; isn&#39;t A, B, C or D")

    token = response.body[/name="token" value="(\h+)"/, 1]
    expect do
      post commit_import_admin_mock_exam_template_path(template), params: { token: token }
    end.to change(MockExamQuestion, :count).by(1)
    expect(MockExamQuestion.last).not_to be_set_published
  end
end
