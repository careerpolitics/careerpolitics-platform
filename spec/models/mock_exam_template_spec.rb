require "rails_helper"

RSpec.describe MockExamTemplate, type: :model do
  let(:template) { create(:mock_exam_template) }

  describe "validations" do
    it { is_expected.to validate_presence_of(:title) }
    it { is_expected.to validate_presence_of(:slug) }

    it "validates uniqueness of slug" do
      create(:mock_exam_template, slug: "duplicate-slug")
      duplicate = build(:mock_exam_template, slug: "duplicate-slug")
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:slug]).to include("has already been taken")
    end

    it { is_expected.to validate_presence_of(:total_questions) }
    it { is_expected.to validate_presence_of(:duration_minutes) }
    it { is_expected.to validate_presence_of(:marks_per_correct) }
    it { is_expected.to validate_presence_of(:negative_marks_per_wrong) }
    it { is_expected.to validate_presence_of(:sections_config) }
    it { is_expected.to validate_numericality_of(:total_questions).is_greater_than(0).only_integer }
    it { is_expected.to validate_numericality_of(:duration_minutes).is_greater_than(0).only_integer }
  end

  describe "timed sections" do
    it "sets the duration to the sum of the section times" do
      template = create(:mock_exam_template, :sectional, duration_minutes: 99)

      expect(template).to be_sectional_timing
      expect(template.duration_minutes).to eq(30)
    end

    it "needs a time for every section or none" do
      template = build(:mock_exam_template, sections_config: [
                         { "name" => "A", "count" => 5, "duration_minutes" => 10 }, { "name" => "B", "count" => 5 },
                       ])

      expect(template).not_to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to have_many(:mock_exam_questions).dependent(:destroy) }
    it { is_expected.to have_many(:mock_exam_attempts).dependent(:destroy) }
    it { is_expected.to have_one(:mock_exam_template_stat).dependent(:destroy) }
    it { is_expected.to belong_to(:subforem).optional }
    it { is_expected.to belong_to(:created_by).optional }
  end

  describe "#slug" do
    it "is auto-generated from title on create" do
      t = create(:mock_exam_template, title: "UPSC Prelims Mock", slug: nil)
      expect(t.slug).to start_with("upsc-prelims-mock-")
    end

    it "is not overwritten if already present" do
      t = create(:mock_exam_template, slug: "custom-slug")
      expect(t.slug).to eq("custom-slug")
    end

    it "is temporary while the test is hidden, and final (then kept) once it's published" do
      t = create(:mock_exam_template, title: "BPSC Prelims Full Mock Test", slug: nil, published: false)
      expect(t).to be_temporary_slug

      t.update!(published: true)
      final = t.slug
      expect(final).to match(/\Abpsc-prelims-full-mock-test-[0-9a-p]{1,4}\z/)

      t.update!(title: "BPSC Prelims Full Mock Test (new pattern)")
      expect(t.reload.slug).to eq(final)
    end
  end

  describe "tags" do
    it "takes up to 4 existing tags and keeps the first as its tag" do
      %w[bpsc psc bihar].each { |name| create(:tag, name: name) }
      t = create(:mock_exam_template, tag_list: %w[psc bpsc bihar])

      expect(t.reload.tag_names).to eq(%w[psc bpsc bihar])
      expect(t.tag.name).to eq("psc")
      expect(build(:mock_exam_template, tag_list: %w[bpsc no_such_tag])).not_to be_valid
    end

    it "gives a test created with only a tag that tag as its list" do
      tag = create(:tag, name: "ssc")

      expect(create(:mock_exam_template, tag: tag).tag_names).to eq(%w[ssc])
    end

    it "links the open recruitments sharing any of its tags" do
      %w[bpsc psc ssc].each { |name| create(:tag, name: name) }
      t = create(:mock_exam_template, tag_list: %w[bpsc psc])
      job = create(:job_post, tag_list: %w[psc])
      create(:job_post, tag_list: %w[ssc])

      expect(t.related_job_posts).to contain_exactly(job)
    end
  end

  describe "#max_possible_score" do
    it "returns total_questions * marks_per_correct" do
      expect(template.max_possible_score).to eq(template.total_questions * template.marks_per_correct)
    end
  end

  describe "#pool_questions" do
    it "returns only questions with nil attempt_id" do
      create(:mock_exam_question, mock_exam_template: template, mock_exam_attempt: nil)
      attempt = create(:mock_exam_attempt, mock_exam_template: template)
      create(:mock_exam_question, mock_exam_template: template, mock_exam_attempt: attempt)

      expect(template.pool_questions.count).to eq(1)
    end
  end

  describe "#pool_ready?" do
    it "returns true when pool has enough questions" do
      template.total_questions.times do |i|
        create(:mock_exam_question, mock_exam_template: template, position: i + 1,
                                    set_published: true)
      end
      expect(template.pool_ready?).to be(true)
    end

    it "returns false when pool is too small" do
      expect(template.pool_ready?).to be(false)
    end
  end

  describe "scopes" do
    it ".active_published returns only active+published templates" do
      create(:mock_exam_template, active: true, published: true)
      create(:mock_exam_template, :unpublished)
      create(:mock_exam_template, active: false, published: true)

      expect(described_class.active_published.count).to eq(1)
    end
  end

  describe ".search_mock_exams" do
    it "finds templates by title" do
      template = create(:mock_exam_template, title: "UPSC Civil Services Prelims")
      results = described_class.search_mock_exams("UPSC")
      expect(results).to include(template)
    end

    it "finds templates by description" do
      template = create(:mock_exam_template, description: "Comprehensive polity assessment")
      results = described_class.search_mock_exams("polity")
      expect(results).to include(template)
    end

    it "supports prefix matching" do
      template = create(:mock_exam_template, title: "Railway Aptitude Test")
      results = described_class.search_mock_exams("Rail")
      expect(results).to include(template)
    end

    it "does not return non-matching templates" do
      create(:mock_exam_template, title: "Banking Exam", description: "Finance test")
      results = described_class.search_mock_exams("cryptocurrency")
      expect(results).to be_empty
    end
  end
end
