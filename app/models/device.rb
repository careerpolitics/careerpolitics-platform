class Device < ApplicationRecord
  belongs_to :consumer_app
  belongs_to :user

  IOS = "iOS".freeze
  ANDROID = "Android".freeze

  enum :platform, { android: ANDROID, ios: IOS }

  validates :platform, inclusion: { in: platforms.keys }
  validates :token, presence: true
  validates :token, uniqueness: { scope: %i[user_id platform consumer_app_id] }

  def create_notification(title, body, payload)
    # There's no need to create notifications for Consumer Apps that aren't
    # operational. This happens when credentials aren't configured or delivery
    # errors have been raised (i.e. expired authentication certificates)
    return unless consumer_app.operational?

    if android?
      android_notification(title, body, payload)
    elsif ios?
      ios_notification(title, body, payload)
    end
  end

  private

  def ios_notification(title, body, payload)
    n = Rpush::Apns2::Notification.new
    n.device_token = token
    n.app = ConsumerApps::RpushAppQuery.call(
      app_bundle: consumer_app.app_bundle,
      platform: platform,
    )
    n.data = {
      aps: {
        alert: {
          title: Settings::Community.community_name,
          subtitle: title,
          body: body.truncate(512)
        },
        "thread-id": Settings::Community.community_name,
        sound: "default",
        # This key is required to modify the notification in the iOS app: https://developer.apple.com/documentation/usernotifications/modifying_content_in_newly_delivered_notifications#2942066
        "mutable-content": 1
      },
      data: payload
    }
    n.save!
  end

  # Data-only message: the Android app always builds the notification itself (channel per
  # category, grouping, deep link), whether it's in the foreground or background. Without a
  # `notification` block the system never shows its own copy or needs a `click_action`.
  def android_notification(title, body, payload)
    n = Rpush::Fcm::Notification.new
    n.app = ConsumerApps::RpushAppQuery.call(
      app_bundle: consumer_app.app_bundle,
      platform: platform,
      )
    # Rpush's FCM (HTTP v1) client sends and validates `device_token`; `registration_ids`
    # is the legacy GCM field and leaves the token blank.
    n.device_token = token
    # Replies, mentions and moderation wake the phone and keep for 3 days; reactions, followers and
    # milestones are normal priority and expire after a day (no burst of old likes after a weekend offline)
    options = payload.respond_to?(:to_h) ? payload.to_h.with_indifferent_access : {}
    urgent = options[:priority].to_s == PushNotifications::NotificationTypes::PRIORITY_HIGH
    n.priority = urgent ? "high" : "normal"
    n.expiry = urgent ? 3.days.to_i : 1.day.to_i
    n.collapse_key = options[:collapse_key] if options[:collapse_key].present?
    n.data = android_data(title, body, payload)
    n.save!
  end

  # FCM v1 requires `data` to be a flat map of string values.
  def android_data(title, body, payload)
    payload.to_h
           .transform_keys(&:to_s)
           .merge("title" => title, "body" => body, "recipient_id" => user_id&.to_s)
           .compact
           .transform_values { |value| value.is_a?(Hash) || value.is_a?(Array) ? value.to_json : value.to_s }
  end
end
