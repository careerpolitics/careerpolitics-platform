# Jobs redesign: a single status instead of the published/approved flags (kept in sync for one release,
# see JobPost#sync_legacy_flags), dates that drive the lifecycle, and structured details for the job page
# and filters.
class AddLifecycleAndDetailsToJobPosts < ActiveRecord::Migration[8.0]
  def change
    # draft / pending / scheduled / published / expired / archived (JobPost::STATUSES)
    add_column :job_posts, :status, :string, null: false, default: "pending"
    add_column :job_posts, :starts_at, :datetime
    add_column :job_posts, :expires_at, :datetime
    add_column :job_posts, :exam_date, :date

    add_column :job_posts, :department, :string
    add_column :job_posts, :state, :string
    add_column :job_posts, :qualification_levels, :string, array: true, null: false, default: []
    add_column :job_posts, :age_min, :integer
    add_column :job_posts, :age_max, :integer
    add_column :job_posts, :salary_min, :integer
    add_column :job_posts, :salary_max, :integer
    add_column :job_posts, :application_fee, :string
    # [{ "label" => "Last date to apply", "date" => "2026-12-05" }, ...]
    add_column :job_posts, :key_dates, :jsonb, null: false, default: []

    add_column :job_posts, :apply_url, :string
    add_column :job_posts, :notification_url, :string
    add_column :job_posts, :official_website, :string
    # Identifies the source notice, so an imported post isn't created twice
    add_column :job_posts, :source_fingerprint, :string
  end
end
