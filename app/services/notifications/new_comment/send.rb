# send notifications about the new comment

module Notifications
  module NewComment
    class Send
      include ActionView::Helpers::TextHelper

      def self.call(...)
        new(...).call
      end

      def initialize(comment)
        @comment = comment
      end

      delegate :user_data, :comment_data, to: Notifications

      def call
        return if comment.score.negative?

        user_ids = Set.new(comment_user_ids + subscribed_user_ids + top_level_user_ids + author_subscriber_user_ids)
        user_ids.delete(comment.user_id)

        json_data = {
          user: user_data(comment.user),
          comment: comment_data(comment)
        }

        user_ids.each do |user_id|
          Notification.create(
            user_id: user_id,
            notifiable_id: comment.id,
            notifiable_type: comment.class.name,
            subforem_id: comment.commentable.subforem_id,
            action: nil,
            json_data: json_data,
          )
        end

        #Send enhanced push notification using UnifiedNotifier
        send_push_notification(user_ids.to_a)
        return unless comment.commentable.organization_id

        Notification.create(
          organization_id: comment.commentable.organization_id,
          notifiable_id: comment.id,
          notifiable_type: comment.class.name,
          action: nil,
          json_data: json_data,
        )
        # no push notifications for organizations yet
      end

      private

      attr_reader :comment

      def user_ids_for(config_name)
        NotificationSubscription
          .where(notifiable_id: comment.commentable_id, notifiable_type: "Article", config: config_name)
          .pluck(:user_id)
      end

      def comment_user_ids
        comment.ancestors.where(receive_notifications: true).pluck(:user_id)
      end

      def subscribed_user_ids
        user_ids_for("all_comments")
      end

      def top_level_user_ids
        return [] if comment.ancestry.present?

        user_ids_for("top_level_comments")
      end

      def author_subscriber_user_ids
        return [] if comment.user_id != comment.commentable.user_id

        user_ids_for("only_author_comments")
      end

      # Each recipient gets the wording that fits them: a reply to their comment, a comment on their post,
      # or a comment in a thread they follow.
      def send_push_notification(user_ids)
        return if user_ids.empty?

        user_ids.group_by { |user_id| notification_type_for(user_id) }.each do |notification_type, ids|
          payload_builder = PushNotifications::Payload::CommentPayload.new(
            comment: comment,
            notification_type: notification_type,
          )

          PushNotifications::UnifiedNotifier.call(
            user_ids: ids,
            payload_builder: payload_builder,
            preference_key: :mobile_comment_notifications,
          )
        end
      end

      def notification_type_for(user_id)
        if comment.parent && comment.parent.user_id == user_id
          :comment_reply
        elsif comment.commentable.user_id == user_id
          :comment_article
        else
          :comment_thread
        end
      end


    end
  end
end
