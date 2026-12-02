class AddLifecycleIndexesToJobPosts < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :job_posts, %i[status post_type position published_at], algorithm: :concurrently,
                                                                       name: "index_job_posts_on_status_listing"
    add_index :job_posts, :expires_at, algorithm: :concurrently
    add_index :job_posts, :state, algorithm: :concurrently
    add_index :job_posts, :qualification_levels, using: :gin, algorithm: :concurrently
    add_index :job_posts, :source_fingerprint, unique: true, where: "source_fingerprint IS NOT NULL",
                                               algorithm: :concurrently
  end
end
