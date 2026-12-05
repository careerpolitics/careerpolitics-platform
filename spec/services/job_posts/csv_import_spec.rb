require "rails_helper"

RSpec.describe JobPosts::CsvImport do
  let(:admin) { create(:user, :super_admin) }

  before { create(:tag, name: "ssc") }

  def import(csv)
    described_class.new(csv, user: admin)
  end

  it "checks the rows without saving, then imports the good ones as pending" do
    result = import(<<~CSV)
      title,organization_name,post_type,tags,deadline_at,vacancies,source_url
      SSC CGL 2026,Staff Selection Commission,online_form,ssc,31/12/2026,17727,https://ssc.gov.in/cgl-2026.pdf
      No organisation,,online_form,ssc,2026-12-31,,
      Bad date,SSC,online_form,ssc,next week,,
    CSV

    expect(JobPost.count).to eq(0)
    expect(result.ok_rows.size).to eq(1)
    expect(result.error_rows.map(&:line)).to eq([3, 4])
    expect(result.error_rows.first.errors).to include("organization_name is required")
    expect(result.error_rows.last.errors.first).to start_with("deadline_at: not a date")

    expect(result.save!).to eq([1, 0])
    job = JobPost.last
    expect(job).to have_attributes(title: "SSC CGL 2026", status: "pending", vacancies: 17_727, user: admin)
    expect(job.deadline_at.to_date).to eq(Date.new(2026, 12, 31))
    expect(job.tag_names).to eq(["ssc"])
  end

  it "updates a job that's already there and keeps its status" do
    existing = JobPosts::Upsert.call({ "title" => "SSC CGL 2026", "organization_name" => "SSC",
                                       "source_url" => "https://ssc.gov.in/cgl-2026.pdf" }, user: admin).job_post
    existing.update!(status: "published")

    result = import(<<~CSV)
      title,organization_name,source_url,vacancies
      SSC CGL 2026 (revised),SSC,https://ssc.gov.in/cgl-2026.pdf,18000
    CSV

    expect(result.ok_rows.first.created).to be(false)
    expect(result.save!).to eq([0, 1])
    expect(existing.reload).to have_attributes(title: "SSC CGL 2026 (revised)", vacancies: 18_000, status: "published")
  end

  it "refuses the same job twice in one file" do
    result = import(<<~CSV)
      title,organization_name,source_url
      SSC CGL,SSC,https://ssc.gov.in/a.pdf
      SSC CGL again,SSC,https://ssc.gov.in/a.pdf
    CSV

    expect(result.error_rows.map(&:line)).to eq([3])
    expect(result.error_rows.first.errors).to include("the same job is on line 2")
  end

  it "explains files it can't use" do
    expect(import("name,company\nx,y\n").error).to start_with("Missing columns: title, organization_name")
    expect(import("title,organization_name\n").error).to eq("The file has no jobs.")
    expect(import("title,organization_name\n\"unclosed,SSC\n").error).to start_with("This isn't a readable CSV file")
  end

  it "has a template that passes its own check" do
    result = import(described_class.template_csv)

    expect(result.error).to be_nil
    expect(result.rows.size).to eq(1)
  end
end
