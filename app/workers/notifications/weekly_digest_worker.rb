module Notifications
  # Once a week (Settings::General.push_weekly_digest_wday / _hour_utc): a push with the week's top posts in the
  # tags each person follows (mobile_weekly_digest, on by default). Runs hourly; does its work in the chosen hour.
  class WeeklyDigestWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: false, lock: :until_executed

    POSTS_PER_TAG = 5

    def perform(force = false)
      now = Time.current.utc
      unless force
        return unless now.wday == Settings::General.push_weekly_digest_wday.to_i &&
                      now.hour == Settings::General.push_weekly_digest_hour_utc.to_i
      end

      week = now.to_date.cweek
      top_by_tag = {}
      recipients.find_each do |setting|
        next unless Rails.cache.write("weekly_digest/#{week}/#{setting.user_id}", 1, expires_in: 8.days, unless_exist: true)

        tag_names = setting.user.cached_followed_tag_names.first(10)
        next if tag_names.empty?

        posts = tag_names.flat_map { |name| top_by_tag[name] ||= top_posts(name) }.uniq.sort_by { |post| -post.public_reactions_count }.first(3)
        next if posts.empty?

        send_digest(setting.user_id, tag_names, posts)
      end
    end

    private

    # People with the digest on and the app installed
    def recipients
      Users::NotificationSetting.where(mobile_weekly_digest: true)
        .where(user_id: Device.select(:user_id))
        .includes(:user)
    end

    def top_posts(tag_name)
      Article.published.cached_tagged_with(tag_name).where(published_at: 7.days.ago..)
        .order(public_reactions_count: :desc).limit(POSTS_PER_TAG).to_a
    end

    def send_digest(user_id, tag_names, posts)
      PushNotifications::UnifiedNotifier.call(
        user_ids: [user_id],
        payload_builder: PushNotifications::Payload::SimplePayload.new(
          :weekly_digest,
          title: I18n.t("services.notifications.push_notifications.weekly_digest.title",
                        tags: tag_names.first(2).map { |name| "##{name}" }.to_sentence),
          body: posts.map(&:title).join(" · "),
          path: "/top/week", target_type: "WeeklyDigest", target_id: Time.zone.today.cweek, group_key: "weekly_digest",
          image_url: posts.first.main_image.presence,
        ),
        preference_key: :mobile_weekly_digest,
      )
    end
  end
end
