# URLs like posts. A record gets a temporary slug when it's created (drafts, pending and scheduled records are never
# public), and its final slug (the title, then a short random suffix) the first time it's published, by any path:
# the admin buttons, approve, bulk publish, the lifecycle worker, the importer. After that the slug never changes by
# itself, so a recruitment or a test keeps one URL for its whole life. An admin can still change it on purpose: the
# old one is kept in previous_slugs and redirects to the new one (find_by_previous_slug). So is the temporary one:
# a preview tab, an admin page or a stage form opened before the first publish still finds the record afterwards.
#
# The including model defines #published_for_slug? (when the record counts as published).
module PublishableSlug
  extend ActiveSupport::Concern

  TEMP_MARKER = "-temp-slug-".freeze
  FORMAT = /\A[0-9a-z\-_]+\z/
  # Keywords first: the title is cut at a word boundary, the suffix stays short
  MAX_BASE_LENGTH = 70

  included do
    before_validation :assign_temporary_slug, on: :create
    before_validation :assign_final_slug, if: :first_publish?
    before_save :remember_previous_slug
    validates :slug, format: { with: FORMAT }, if: :slug_changed?
  end

  class_methods do
    # The record that used to live at [slug] (its URL was changed on purpose since)
    def find_by_previous_slug(slug)
      return if slug.blank?

      where("? = ANY (#{table_name}.previous_slugs)", slug.to_s).first
    end
  end

  def temporary_slug?
    slug.to_s.include?(TEMP_MARKER)
  end

  private

  def slug_base
    base = title.to_s.parameterize.truncate(MAX_BASE_LENGTH, separator: "-", omission: "").delete_suffix("-")
    base.presence || self.class.model_name.singular.dasherize
  end

  def assign_temporary_slug
    return if slug.present?

    self.slug = "#{slug_base}#{TEMP_MARKER}#{SecureRandom.hex(4)}"
  end

  # The base and a random suffix (as Article#title_to_slug does); another try on a clash
  def assign_final_slug
    candidates = Array.new(5) { "#{slug_base}-#{rand(100_000).to_s(26)}" }
    self.slug = candidates.find { |candidate| !self.class.where.not(id: id).exists?(slug: candidate) } ||
                "#{slug_base}-#{SecureRandom.hex(4)}"
  end

  def first_publish?
    temporary_slug? && published_for_slug?
  end

  # Every URL the record had keeps working: changed ones redirect, and the temporary one (only ever seen by admins:
  # the "View page" preview, open admin tabs) leads to the published record instead of a 404
  def remember_previous_slug
    return unless persisted? && will_save_change_to_slug?

    old_slug = slug_in_database
    return if old_slug.blank?

    self.previous_slugs = (Array(previous_slugs) | [old_slug]) - [slug]
  end
end
