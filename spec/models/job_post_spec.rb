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

    it "only accepts known states and qualification levels" do
      expect(build(:job_post, state: "Bihar", qualification_levels: %w[graduate])).to be_valid
      expect(build(:job_post, state: "Atlantis")).not_to be_valid
      expect(build(:job_post, qualification_levels: %w[phd])).not_to be_valid
    end

    it "takes up to 4 existing tags, the first being the primary" do
      %w[bpsc bihar teaching psc police].each { |name| create(:tag, name: name) }

      job = create(:job_post, tag_list: %w[bpsc bihar teaching psc])

      expect(job.reload.tag_names).to eq(%w[bpsc bihar teaching psc])
      expect(job.primary_tag_name).to eq("bpsc")
      expect(job.primary_tag).to eq(Tag.find_by(name: "bpsc"))
      expect(build(:job_post, tag_list: %w[bpsc bihar teaching psc police])).not_to be_valid
    end

    it "refuses tags that don't exist (a typo would reach nobody)" do
      create(:tag, name: "bpsc")
      job = build(:job_post, tag_list: %w[bpsc bpsc_exam])

      expect(job).not_to be_valid
      expect(job.errors[:tag_list].join).to include("bpsc_exam")
      expect(Tag.exists?(name: "bpsc_exam")).to be(false)
    end
  end

  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to have_many(:saved_jobs).dependent(:delete_all) }
  end

  describe "status" do
    it "no longer uses the old published / approved / category columns" do
      expect(described_class.ignored_columns).to include("published", "approved", "category")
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

    it ".tagged_with_any returns posts with any of the tags" do
      %w[bpsc ssc upsc].each { |name| create(:tag, name: name) }
      bpsc = create(:job_post, tag_list: %w[bpsc])
      ssc = create(:job_post, tag_list: %w[ssc])
      create(:job_post, tag_list: %w[upsc])

      expect(described_class.tagged_with_any(%w[bpsc ssc])).to contain_exactly(bpsc, ssc)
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

    it "closes a post even when old data fails a newer validation" do
      job = create(:job_post, :online_form, deadline_at: 2.days.ago)
      job.update_columns(status: "published", expires_at: 1.day.ago, color: "not-a-colour")

      described_class.advance_lifecycle!

      expect(job.reload).to be_status_expired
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

  describe "URLs (PublishableSlug)" do
    it "gives a draft a temporary URL and the first publish its final one, kept since" do
      job = create(:job_post, :pending, title: "BPSC AEDO Recruitment 2025", slug: nil)
      expect(job.slug).to match(/\Abpsc-aedo-recruitment-2025-temp-slug-\h{8}\z/)
      expect(job).to be_temporary_slug

      job.update!(status: "published")
      final = job.slug
      expect(final).to match(/\Abpsc-aedo-recruitment-2025-[0-9a-p]{1,4}\z/)

      job.update!(title: "BPSC AEDO Recruitment 2025: Admit Card Out", status: "expired")
      job.update!(status: "published")
      expect(job.reload.slug).to eq(final)
    end

    it "assigns the final URL by every publish path, such as the lifecycle worker" do
      job = create(:job_post, :pending, status: "scheduled", starts_at: 1.minute.ago, slug: nil)

      described_class.advance_lifecycle!

      expect(job.reload).not_to be_temporary_slug
    end

    it "gives a post published straight away its final URL" do
      expect(create(:job_post, slug: nil, title: "SSC GD 2027")).not_to be_temporary_slug
    end

    it "keeps the URL of an existing record" do
      expect(create(:job_post, slug: "custom-slug-123").slug).to eq("custom-slug-123")
    end

    it "tries another suffix when the final URL is taken" do
      create(:job_post, slug: "ssc-gd-2027-a")
      job = create(:job_post, :pending, title: "SSC GD 2027", slug: nil)
      allow(job).to receive(:rand).and_return(10, 11) # "a" (taken), then "b"

      job.update!(status: "published")

      expect(job.slug).to eq("ssc-gd-2027-b")
    end

    it "keeps the temporary URL, so links opened before the first publish still find the post" do
      job = create(:job_post, :pending, title: "SSC CGL 2026", slug: nil)
      temporary = job.slug

      job.update!(status: "published")

      expect(job.previous_slugs).to eq([temporary])
      expect(described_class.find_by_previous_slug(temporary)).to eq(job)
      expect(described_class.find_by_param!(temporary)).to eq(job)
    end

    it "builds links from the saved URL while an unsaved one is pending (a publish that failed validation)" do
      job = create(:job_post, :pending, title: "SSC CGL 2026", slug: nil)
      temporary = job.slug

      job.assign_attributes(status: "published", title: "")
      expect(job).not_to be_valid # the final slug was assigned before validating

      expect(job.slug).not_to eq(temporary)
      expect(job.to_param).to eq(temporary)
    end

    it "keeps the old URL when an admin changes it on purpose (it redirects)" do
      job = create(:job_post, slug: "ssc-cgl-2026-k3f")

      job.update!(slug: "ssc-cgl-2026")

      expect(job.previous_slugs).to eq(["ssc-cgl-2026-k3f"])
      expect(described_class.find_by_previous_slug("ssc-cgl-2026-k3f")).to eq(job)
    end
  end

  describe ".find_by_param!" do
    it "finds by slug, and by id only for all-digit params" do
      job = create(:job_post, slug: "upsc-cse-2026")
      digits_first = create(:job_post, slug: "#{job.id}nd-bpsc-cce-2026")

      expect(described_class.find_by_param!("upsc-cse-2026")).to eq(job)
      expect(described_class.find_by_param!(job.id.to_s)).to eq(job)
      expect(described_class.find_by_param!(digits_first.slug)).to eq(digits_first)
      expect { described_class.find_by_param!("#{job.id}-not-a-slug") }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe ".search_job_posts" do
    it "finds posts by title, description, organisation and tags" do
      create(:tag, name: "banking")
      by_title = create(:job_post, title: "Railway Board Vacancy")
      by_description = create(:job_post, description: "Apply online for clerk posts")
      by_org = create(:job_post, organization_name: "Reserve Bank of India")
      by_tag = create(:job_post, tag_list: %w[banking])

      expect(described_class.search_job_posts("Railway")).to include(by_title)
      expect(described_class.search_job_posts("clerk")).to include(by_description)
      expect(described_class.search_job_posts("Reserve")).to include(by_org)
      expect(described_class.search_job_posts("banking")).to include(by_tag)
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
    it "returns open jobs sharing any tag, the most shared tags first, excluding itself" do
      %w[bpsc bihar psc banking].each { |name| create(:tag, name: name) }
      job = create(:job_post, tag_list: %w[bpsc bihar psc])
      one_tag = create(:job_post, tag_list: %w[psc])
      two_tags = create(:job_post, tag_list: %w[bihar bpsc])
      create(:job_post, tag_list: %w[banking])
      create(:job_post, :pending, tag_list: %w[bpsc])

      expect(job.related_jobs).to eq([two_tags, one_tag])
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

  it "stays when the account that created it is deleted" do
    job = create(:job_post)

    job.user.destroy!

    expect(job.reload.user_id).to be_nil
  end

  it "needs a publish time to be scheduled" do
    expect(build(:job_post, status: "scheduled", starts_at: nil)).not_to be_valid
    expect(build(:job_post, status: "scheduled", starts_at: 1.day.from_now)).to be_valid
  end

  describe "stages (#recalculate_from_stages!)" do
    it "reopens a closed post and moves its last date when applications reopen" do
      job = create(:job_post, :online_form, status: "expired", deadline_at: 5.days.ago)

      create(:job_post_update, job_post: job, kind: "online_form", event_date: 12.days.from_now.to_date)

      job.reload
      expect(job).to be_status_published
      expect(job.deadline_at.to_date).to eq(12.days.from_now.to_date)
      expect(job.display_status).to eq(:open)
      expect(job.expires_at).to eq(13.days.from_now.to_date.beginning_of_day)
      # The first application window is kept as a stage, so the timeline shows both
      expect(job.updates.where(kind: "online_form").pluck(:event_date))
        .to contain_exactly(5.days.ago.to_date, 12.days.from_now.to_date)
    end

    it "keeps the post open while an exam's date is to be announced (BPSC 72nd CCE)" do
      job = create(:job_post, :online_form, deadline_at: 30.days.ago)
      exam = create(:job_post_update, job_post: job, kind: "exam", title: "Prelims exam",
                                      event_date: 10.days.from_now.to_date)
      expect(job.reload.display_status).to eq(:exam)

      exam.update!(event_date: nil, notes: "Postponed again; new date awaited")
      job.reload
      expect(job.expires_at).to be_nil
      expect(job.display_status).to eq(:tba)
      expect(job).not_to be_closed # its form closed long ago, but the recruitment has moved on to the exam
      described_class.advance_lifecycle!
      expect(job.reload).to be_status_published

      exam.update!(event_date: 40.days.from_now.to_date)
      expect(job.reload.exam_date).to eq(40.days.from_now.to_date)
      expect(job.display_status).to eq(:exam)
    end

    it "shows an exam that was held as awaiting its result, and keeps the post listed" do
      job = create(:job_post)
      create(:job_post_update, job_post: job, kind: "exam", event_date: 3.days.ago.to_date)

      job.reload
      expect(job.display_status).to eq(:awaiting)
      expect(job.expires_at).to be > Time.current
    end

    it "doesn't change the current stage on a text-only edit" do
      job = create(:job_post)
      admit_card = create(:job_post_update, job_post: job, kind: "admit_card")
      Timecop.travel(1.minute.from_now) { create(:job_post_update, job_post: job, kind: "exam", event_date: 20.days.from_now.to_date) }

      Timecop.travel(2.minutes.from_now) { admit_card.update!(notes: "Download with your registration number") }

      expect(job.reload.current_update.kind).to eq("exam")
    end

    it "works the post out again when a stage is deleted" do
      job = create(:job_post, post_type: "new_update")
      create(:job_post_update, job_post: job, kind: "admit_card", event_date: 5.days.from_now.to_date)
      result = Timecop.travel(1.minute.from_now) { create(:job_post_update, job_post: job, kind: "result", event_date: Time.zone.today) }
      expect(job.reload.post_type).to eq("new_update")

      result.destroy!

      expect(job.reload.post_type).to eq("admit_card")
      expect(job.current_update.kind).to eq("admit_card")
    end
  end

  describe "#recently_updated_at" do
    it "is when the current stage changed, if that was in the last week" do
      job = create(:job_post)
      expect(job.recently_updated_at).to be_nil

      create(:job_post_update, job_post: job)

      expect(job.reload.recently_updated_at).to be_within(1.minute).of(Time.current)
    end
  end
end
