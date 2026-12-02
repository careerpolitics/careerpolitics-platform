require "rails_helper"

RSpec.describe JobPost, type: :model do
  subject { build(:job_post) }

  describe "validations" do
    it { is_expected.to validate_presence_of(:title) }
    it { is_expected.to validate_uniqueness_of(:slug) }

    it "is invalid without a slug on an existing record" do
      job = create(:job_post)
      job.slug = nil
      expect(job).not_to be_valid
      expect(job.errors[:slug]).to be_present
    end

    it "accepts relative and absolute http(s) links" do
      expect(build(:job_post, link: "/the_cp_team/notice")).to be_valid
      expect(build(:job_post, link: "https://example.com/apply")).to be_valid
    end

    it "rejects other link schemes" do
      expect(build(:job_post, link: "ftp://invalid.com")).not_to be_valid
    end

    it "only accepts http(s) official links (they become hrefs)" do
      job = build(:job_post, apply_url: "javascript:alert(1)", notification_url: "https://ssc.gov.in/notice.pdf")
      expect(job).not_to be_valid
      expect(job.errors[:apply_url]).to be_present
      expect(job.errors[:notification_url]).to be_empty
    end

    it "only accepts hex colours (used in style attributes)" do
      expect(build(:job_post, color: "#0bac68")).to be_valid
      expect(build(:job_post, color: "red; background:url(x)")).not_to be_valid
    end

    it "only accepts known categories, states and qualification levels" do
      expect(build(:job_post, category: "banking", state: "Bihar", qualification_levels: %w[graduate])).to be_valid
      expect(build(:job_post, category: "Banking")).not_to be_valid
      expect(build(:job_post, state: "Atlantis")).not_to be_valid
      expect(build(:job_post, qualification_levels: %w[phd])).not_to be_valid
    end

    it "keeps an existing free-text category until it's changed" do
      job = create(:job_post)
      job.update_column(:category, "Old Category")
      expect(job.reload).to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to have_many(:saved_jobs).dependent(:delete_all) }
  end

  describe "status" do
    it "no longer uses the old published / approved columns" do
      expect(described_class.ignored_columns).to include("published", "approved")
    end
  end

  describe "scopes" do
    it ".available returns only published posts" do
      open_post = create(:job_post)
      create(:job_post, :pending)
      create(:job_post, status: "expired")

      expect(described_class.available).to contain_exactly(open_post)
    end

    it ".listed also includes recently closed posts" do
      open_post = create(:job_post)
      closed = create(:job_post, status: "expired")
      create(:job_post, status: "archived")

      expect(described_class.listed).to contain_exactly(open_post, closed)
    end

    it ".closing_soon returns open online forms with a last date in the next week" do
      soon = create(:job_post, :online_form, deadline_at: 3.days.from_now)
      create(:job_post, :online_form, deadline_at: 30.days.from_now)
      create(:job_post, post_type: "admit_card", deadline_at: 3.days.from_now)

      expect(described_class.closing_soon).to contain_exactly(soon)
    end

    it ".by_post_type filters by post_type" do
      create(:job_post, post_type: "admit_card")
      create(:job_post, post_type: "new_update")

      expect(described_class.by_post_type("admit_card").count).to eq(1)
    end
  end

  describe ".advance_lifecycle!" do
    it "publishes scheduled posts, closes posts past their last date and archives long-closed ones" do
      scheduled = create(:job_post, :pending, status: "scheduled", starts_at: 1.hour.ago)
      ending = create(:job_post, :online_form, deadline_at: 2.days.ago)
      long_closed = create(:job_post, status: "expired", expires_at: (JobPost::CLOSED_LIST_DAYS + 1).days.ago)
      open_post = create(:job_post, :online_form)

      described_class.advance_lifecycle!

      expect(scheduled.reload).to be_status_published
      expect(ending.reload).to be_status_expired
      expect(long_closed.reload).to be_status_archived
      expect(open_post.reload).to be_status_published
    end
  end

  describe "#expires_at" do
    it "defaults to the day after an online form's last date" do
      job = create(:job_post, :online_form, deadline_at: Time.zone.parse("2026-12-05 18:00"))
      expect(job.expires_at).to eq(Time.zone.parse("2026-12-06 00:00"))
    end

    it "defaults to the day after an admit card's exam" do
      job = create(:job_post, post_type: "admit_card", exam_date: Date.new(2026, 12, 14))
      expect(job.expires_at).to eq(Time.zone.parse("2026-12-15 00:00"))
    end
  end

  describe "#display_status" do
    it "says how much time is left on an online form" do
      expect(build(:job_post, :online_form, deadline_at: 3.days.from_now).display_status).to eq(:closing_soon)
      expect(build(:job_post, :online_form, deadline_at: 30.days.from_now).display_status).to eq(:open)
      expect(build(:job_post, :online_form, deadline_at: 2.days.ago).display_status).to eq(:closed)
    end

    it "shows the exam date for admit cards" do
      expect(build(:job_post, post_type: "admit_card", exam_date: 5.days.from_now.to_date).display_status).to eq(:exam)
    end
  end

  describe "#important_dates_list" do
    it "uses the structured dates, oldest first" do
      job = build(:job_post, key_dates: [{ "label" => "Exam", "date" => "2027-02-15" },
                                         { "label" => "Last date to apply", "date" => "2026-12-05" }])

      expect(job.important_dates_list.map { |entry| entry[:label] }).to eq(["Last date to apply", "Exam"])
    end

    it "falls back to the last date and exam date" do
      job = build(:job_post, deadline_at: Time.zone.parse("2026-12-05"), exam_date: Date.new(2027, 1, 10), key_dates: [])

      expect(job.important_dates_list.map { |entry| entry[:date] }).to eq([Date.new(2026, 12, 5), Date.new(2027, 1, 10)])
    end
  end

  describe "#apply_link and #article_path" do
    it "uses the apply URL, and a companion article on this site" do
      job = build(:job_post, apply_url: "https://ssc.gov.in/apply", link: "/the_cp_team/ssc-cgl-syllabus")

      expect(job.apply_link).to eq("https://ssc.gov.in/apply")
      expect(job.article_path).to eq("/the_cp_team/ssc-cgl-syllabus")
    end

    it "treats an external link as the apply link when there's no apply URL" do
      job = build(:job_post, apply_url: nil, link: "https://example.gov.in/recruitment")

      expect(job.apply_link).to eq("https://example.gov.in/recruitment")
      expect(job.article_path).to be_nil
    end
  end

  describe "#path" do
    it "returns /jobs/:slug" do
      job = build(:job_post, slug: "upsc-2026")
      expect(job.path).to eq("/jobs/upsc-2026")
    end
  end

  describe "#badge_type" do
    it "returns 'new' when published within the last 3 days" do
      expect(build(:job_post, published_at: 1.day.ago).badge_type).to eq("new")
    end

    it "returns 'last_day' on an online form's last day" do
      expect(build(:job_post, :online_form, deadline_at: Time.current).badge_type).to eq("last_day")
    end

    it "returns nil for older posts" do
      expect(build(:job_post, published_at: 10.days.ago).badge_type).to be_nil
    end
  end

  describe "#slug auto-generation" do
    it "generates slug from title when not provided" do
      job = create(:job_post, title: "UPSC Notification 2025", slug: nil)
      expect(job.slug).to start_with("upsc-notification-2025")
    end

    it "does not overwrite existing slug" do
      job = create(:job_post, slug: "custom-slug-123")
      expect(job.slug).to eq("custom-slug-123")
    end

    it "appends counter for duplicate slugs" do
      create(:job_post, slug: "duplicate-slug")
      job2 = create(:job_post, title: "Duplicate Slug", slug: nil)
      expect(job2.slug).to eq("duplicate-slug-1")
    end
  end

  describe ".search_job_posts" do
    it "finds posts by title, description, organisation and category" do
      by_title = create(:job_post, title: "Railway Board Vacancy")
      by_description = create(:job_post, description: "Apply online for clerk posts")
      by_org = create(:job_post, organization_name: "Reserve Bank of India")
      by_category = create(:job_post, category: "banking")

      expect(described_class.search_job_posts("Railway")).to include(by_title)
      expect(described_class.search_job_posts("clerk")).to include(by_description)
      expect(described_class.search_job_posts("Reserve")).to include(by_org)
      expect(described_class.search_job_posts("banking")).to include(by_category)
    end

    it "supports prefix matching" do
      job = create(:job_post, title: "Defence Ministry")
      expect(described_class.search_job_posts("Defen")).to include(job)
    end

    it "does not return non-matching posts" do
      create(:job_post, title: "Banking Exam", description: "Finance")
      expect(described_class.search_job_posts("cryptocurrency")).to be_empty
    end
  end

  describe "#employment_type_schema_value" do
    it "maps full_time to FULL_TIME" do
      expect(build(:job_post, employment_type: "full_time").employment_type_schema_value).to eq("FULL_TIME")
    end

    it "returns nil when employment_type is blank" do
      expect(build(:job_post, employment_type: nil).employment_type_schema_value).to be_nil
    end
  end

  describe "#related_jobs" do
    it "returns open jobs in the same category, excluding itself" do
      job1 = create(:job_post, category: "ssc")
      job2 = create(:job_post, category: "ssc")
      create(:job_post, category: "banking")
      create(:job_post, :pending, category: "ssc")

      expect(job1.related_jobs).to contain_exactly(job2)
    end
  end

  it "doesn't accept links that browsers treat as another site" do
    %w[//other.example /\\other.example].each do |link|
      expect(build(:job_post, link: link)).not_to be_valid
    end
    expect(build(:job_post, link: "/the_cp_team/ssc-cgl-2026")).to be_valid
  end

  describe "extended last date" do
    it "reopens a closed post when its last date moves into the future" do
      job = create(:job_post, :online_form, status: "expired", deadline_at: 2.days.ago)

      job.update!(deadline_at: 10.days.from_now)

      expect(job).to be_status_published
    end
  end

  describe ".advance_lifecycle!" do
    it "closes a post even when old data fails a newer validation" do
      job = create(:job_post, :online_form, deadline_at: 2.days.ago)
      job.update_columns(status: "published", expires_at: 1.day.ago, color: "not-a-colour")

      described_class.advance_lifecycle!

      expect(job.reload).to be_status_expired
    end
  end

  it "stays when the account that created it is deleted" do
    job = create(:job_post)

    job.user.destroy!

    expect(job.reload.user_id).to be_nil
  end

  it "needs a publish time to be scheduled" do
    expect(build(:job_post, status: "scheduled", starts_at: nil)).not_to be_valid
    expect(build(:job_post, status: "scheduled", starts_at: 1.day.from_now)).to be_valid
  end
end
