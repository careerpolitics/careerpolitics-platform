# Job posts and mock tests are listed on the pages of their tags ("Open jobs" / "Mock tests" blocks, edge-cached
# under "tag-<name>-jobs-tests"): purged when a record changes, for its old and new tags.
module PurgesTagHub
  extend ActiveSupport::Concern

  included do
    after_commit :purge_tag_hub
  end

  private

  def purge_tag_hub
    names = (Array(tags_array) | Array(saved_change_to_tags_array&.first)).compact_blank
    return if names.empty?

    EdgeCache::PurgeByKeyWorker.perform_async(names.map { |name| "tag-#{name}-jobs-tests" }, names.map { |name| "/t/#{name}" })
  end
end
