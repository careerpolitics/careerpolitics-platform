require "rails_helper"

RSpec.describe JobPostsHelper, type: :helper do
  describe "#job_post_status_chip" do
    it "says how long an online form stays open" do
      expect(helper.job_post_status_chip(build(:job_post, :online_form, deadline_at: 3.days.from_now))).to include("Closes in 3 days")
      expect(helper.job_post_status_chip(build(:job_post, :online_form, deadline_at: 2.days.ago))).to include("Closed")
    end
  end

  describe "#job_posts_filter_path" do
    it "changes one filter and drops the page" do
      path = helper.job_posts_filter_path({ category: "ssc", page: "3" }, state: "Bihar")

      expect(path).to include("category=ssc")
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
