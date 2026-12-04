# frozen_string_literal: true

module PushNotifications
  # One daily limit for the pushes that come from follows (new posts, new jobs, stage announcements, new mock
  # tests), whatever the type, so following many tags doesn't multiply it: Settings::General.push_followed_posts_daily_limit.
  # Pushes about the person's own activity (replies, mentions, "finish your test") don't count.
  module DailyCap
    module_function

    # The [user_ids] still under today's limit; each one returned uses up one push
    def take(user_ids)
      user_ids.select { |user_id| take_one?(user_id) }
    end

    def take_one?(user_id)
      key = "follow_pushes:#{user_id}:#{Time.zone.today}"
      Rails.cache.increment(key, 1, expires_in: 1.day).to_i <= limit
    end

    def limit
      Settings::General.push_followed_posts_daily_limit.to_i
    end
  end
end
