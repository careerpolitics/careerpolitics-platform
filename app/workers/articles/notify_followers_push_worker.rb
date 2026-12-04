module Articles
  # A post was published: a push to the people who follow its author, organisation or one of its tags and opted
  # in (mobile_followed_post_notifications, off by default), under the shared daily limit for pushes from follows
  # (PushNotifications::DailyCap). (The bell notifications for followers are Notifications::NotifiableAction::Send.)
  class NotifyFollowersPushWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: 1

    def perform(article_id)
      article = Article.published.find_by(id: article_id)
      return unless article

      PushNotifications::FollowerPush.call(
        follower_ids: follower_ids(article),
        preference_key: :mobile_followed_post_notifications,
        payload_builder: PushNotifications::Payload::SimplePayload.new(
          :followed_post,
          title: I18n.t("services.notifications.push_notifications.post.from_user_title", name: article.user.name),
          body: article.title,
          path: article.path, target_type: "Article", target_id: article.id, group_key: "article_#{article.id}",
          image_url: article.main_image.presence, actor: article.user,
        ),
      )
    end

    private

    # Followers of the author or organisation, and of any of the post's tags, once each, without the author
    def follower_ids(article)
      people = Follow.where(follower_type: "User")
        .where("(followable_type = 'User' AND followable_id = :user) OR " \
               "(followable_type = 'Organization' AND followable_id = :org)",
               user: article.user_id, org: article.organization_id || 0)
        .where.not(follower_id: article.user_id)
        .distinct.pluck(:follower_id)
      tags = Follows::TagAudience.call(tag_names: article.decorate.cached_tag_list_array, exclude_user_ids: [article.user_id])
      people | tags
    end
  end
end
