# frozen_string_literal: true

module PushNotifications
  # A push about something people follow: only to those of [follower_ids] who turned this kind of push on
  # ([preference_key], off by default), and only while they're under the shared daily limit (DailyCap).
  module FollowerPush
    module_function

    def call(follower_ids:, preference_key:, payload_builder:)
      return if follower_ids.empty?

      opted_in = Users::NotificationSetting.where(user_id: follower_ids.uniq, preference_key => true).pluck(:user_id)
      user_ids = DailyCap.take(opted_in)
      return if user_ids.empty?

      UnifiedNotifier.call(user_ids: user_ids, payload_builder: payload_builder, preference_key: preference_key)
    end
  end
end
