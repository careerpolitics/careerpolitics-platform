# Copies of official PDFs, uploaded by an admin, shown when the official link is down
class AddPdfMirrorsToJobPosts < ActiveRecord::Migration[8.0]
  def change
    add_column :job_posts, :notification_mirror, :string
    add_column :job_post_updates, :pdf_mirror, :string
  end
end
