module Articles
  # A post was published: a push to the people who follow its author, organisation or one of its tags and opted
  # in (mobile_followed_post_notifications, off by default), at most Settings::General.push_followed_posts_daily_limit
  # a day each. (The bell notifications for followers are Notifications::NotifiableAction::Send.)
  class NotifyFollowersPushWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: 1

    def perform(article_id)
      article = Article.published.find_by(id: article_id)
      return unless article

      opted_in = Users::NotificationSetting.where(user_id: follower_ids(article), mobile_followed_post_notifications: true)
        .where.not(user_id: article.user_id).pluck(:user_id)
      user_ids = opted_in.select { |user_id| under_daily_limit?(user_id) }
      return if user_ids.empty?

      PushNotifications::UnifiedNotifier.call(
        user_ids: user_ids,
        payload_builder: PushNotifications::Payload::SimplePayload.new(
          :followed_post,
          title: I18n.t("services.notifications.push_notifications.post.from_user_title", name: article.user.name),
          body: article.title,
          path: article.path, target_type: "Article", target_id: article.id, group_key: "article_#{article.id}",
          image_url: article.main_image.presence, actor: article.user,
        ),
        preference_key: :mobile_followed_post_notifications,
      )
    end

    private

    def follower_ids(article)
      tag_ids = Tag.where(name: article.decorate.cached_tag_list_array).ids
      Follow.where(follower_type: "User")
        .where("(followable_type = 'User' AND followable_id = :user) OR " \
               "(followable_type = 'Organization' AND followable_id = :org) OR " \
               "(followable_type IN ('ActsAsTaggableOn::Tag', 'Tag') AND followable_id IN (:tags))",
               user: article.user_id, org: article.organization_id || 0, tags: tag_ids.presence || [0])
        .distinct.pluck(:follower_id)
    end

    def under_daily_limit?(user_id)
      key = "followed_post_pushes:#{user_id}:#{Time.zone.today}"
      Rails.cache.increment(key, 1, expires_in: 1.day).to_i <= Settings::General.push_followed_posts_daily_limit.to_i
    end
  end
end
