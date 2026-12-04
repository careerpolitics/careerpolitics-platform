require "rails_helper"

RSpec.describe JobPostsHelper, type: :helper do
  describe "#job_post_status_chip" do
    it "says how long an online form stays open" do
      expect(helper.job_post_status_chip(build(:job_post, :online_form, deadline_at: 3.days.from_now))).to include("Closes in 3 days")
      expect(helper.job_post_status_chip(build(:job_post, :online_form, deadline_at: 2.days.ago))).to include("Closed")
    end

    it "says when an exam's date is to be announced, and when its result is awaited" do
      job = create(:job_post)
      exam = create(:job_post_update, job_post: job, kind: "exam", title: "Prelims exam", event_date: nil)
      expect(helper.job_post_status_text(job.reload)).to eq("Prelims exam · date to be announced")

      exam.update!(event_date: 3.days.ago.to_date)
      expect(helper.job_post_status_text(job.reload)).to eq("Exam held · result awaited")
    end
  end

  describe "#job_post_freshness" do
    it "says when the current stage changed, else when the post was published" do
      job = create(:job_post, published_at: 3.days.ago)
      expect(helper.job_post_freshness(job)).to eq("Posted 3 days ago")

      create(:job_post_update, job_post: job, kind: "admit_card", title: nil)
      expect(helper.job_post_freshness(job.reload)).to start_with("Updated less than a minute ago: admit card")
    end
  end

  describe "#job_post_stage_date_label" do
    it "asks for the date that matters for the stage" do
      expect(helper.job_post_stage_date_label("online_form")).to eq("Last date")
      expect(helper.job_post_stage_date_label("admit_card")).to eq("Exam date (not the release date)")
      expect(helper.job_post_stage_date_label("result")).to eq("Declared on")
      expect(helper.job_post_stage_date_label("other")).to eq("Date")
    end
  end

  describe "#job_post_timeline" do
    it "lists undated stages last" do
      job = create(:job_post)
      create(:job_post_update, job_post: job, kind: "exam", title: "Prelims exam", event_date: nil)
      create(:job_post_update, job_post: job, kind: "admit_card", title: "Admit card", event_date: 5.days.from_now.to_date)

      expect(helper.job_post_timeline(job.reload).map { |entry| entry[:title] }.last).to eq("Prelims exam")
    end
  end

  describe "#job_posts_filter_path" do
    it "changes one filter and drops the page" do
      path = helper.job_posts_filter_path({ tag: "ssc", page: "3" }, state: "Bihar")

      expect(path).to include("tag=ssc")
      expect(path).to include("state=Bihar")
      expect(path).not_to include("page=")
    end
  end

  describe "#job_post_salary" do
    it "formats the numeric range, else the old text" do
      expect(helper.job_post_salary(build(:job_post, salary_min: 25_500, salary_max: 81_100))).to eq("₹25,500 – ₹81,100")
      expect(helper.job_post_salary(build(:job_post, salary_range: "Level 7"))).to eq("Level 7")
    end
  end
end
