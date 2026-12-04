module Follows
  # The people who follow any of [tag_names], once each (someone following three of a job's tags is one person),
  # minus [exclude_user_ids] (the author). Used for every push that comes from a tag follow: new posts, new jobs,
  # stage announcements, new mock tests.
  class TagAudience
    def self.call(...)
      new(...).call
    end

    def initialize(tag_names:, exclude_user_ids: [])
      @tag_names = Array(tag_names).compact_blank.map(&:to_s).uniq
      @exclude_user_ids = Array(exclude_user_ids).compact
    end

    def call
      return [] if tag_names.empty?

      tag_ids = Tag.where(name: tag_names).ids
      return [] if tag_ids.empty?

      Follow.where(followable_id: tag_ids, followable_type: %w[ActsAsTaggableOn::Tag Tag], follower_type: "User")
        .where.not(follower_id: exclude_user_ids)
        .distinct.pluck(:follower_id)
    end

    private

    attr_reader :tag_names, :exclude_user_ids
  end
end
