require "rails_helper"

RSpec.describe MockExams::QuestionImport do
  let(:template) { create(:mock_exam_template) }
  let(:header) { "section,question,question_hi,a,b,c,d,answer,explanation,explanation_hi,topics,difficulty\n" }

  it "checks every row and saves the good ones as an unpublished set" do
    create(:mock_exam_question, mock_exam_template: template, pool_set: 1, question_text: "Who wrote the Constitution?")
    csv = header + <<~CSV
      General Knowledge,Capital of India?,,Delhi,Mumbai,Pune,Agra,A,,,"Geography; Capitals",easy
      General Knowledge,Who wrote the Constitution?,,A,B,C,D,B,,,,
      Englsh,Synonym of candid?,,Frank,Shy,Rude,Calm,A,,,,
      Current Affairs,Odd one out?,,8,27,,100,E,,,,
    CSV

    import = described_class.new(template, csv)

    expect(import.ok_rows.size).to eq(1)
    expect(import.error_rows.map(&:line)).to eq([3, 4, 5])
    expect(import.error_rows.last.errors).to include("Option C is empty", "Answer \"E\" isn't A, B, C or D")

    set_number = import.save!
    question = template.pool_questions.find_by(pool_set: set_number)
    expect(question).to have_attributes(question_text: "Capital of India?", correct_option_key: "A", set_published: false,
                                        topic_tags: %w[Geography Capitals], difficulty: "easy")
  end

  it "reports missing columns" do
    import = described_class.new(template, "question,answer\nX,A\n")

    expect(import.error).to include("Missing columns")
  end
end
