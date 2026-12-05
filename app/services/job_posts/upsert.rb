module JobPosts
  # A job post from an importer (the import API, the admin CSV import): upserted by source_fingerprint (given, or
  # worked out from the source URL / title, organisation and last date). A new one lands as pending in the admin
  # review queue; an existing one is updated and keeps its status.
  module Upsert
    Result = Struct.new(:job_post, :created, :fingerprint, keyword_init: true)

    module_function

    # The post with [attributes] assigned (saved only by [call]): to check a row before importing it
    def build(attributes, user:)
      attributes = attributes.stringify_keys
      fingerprint = attributes.delete("source_fingerprint").presence || fingerprint_for(attributes)
      job_post = JobPost.find_by(source_fingerprint: fingerprint)
      created = job_post.nil?
      job_post ||= JobPost.new(status: "pending", user: user, source_fingerprint: fingerprint)
      job_post.assign_attributes(attributes)
      Result.new(job_post: job_post, created: created, fingerprint: fingerprint)
    end

    def call(attributes, user:)
      result = build(attributes, user: user)
      result.job_post.save!
      result
    end

    def fingerprint_for(attributes)
      basis = attributes["source_url"].presence ||
              [attributes["title"], attributes["organization_name"], attributes["deadline_at"]].join("|")
      Digest::SHA256.hexdigest(basis.to_s.downcase.squish)[0, 32]
    end
  end
end
