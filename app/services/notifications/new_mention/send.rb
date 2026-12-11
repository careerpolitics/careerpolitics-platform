module Notifications
  module NewMention
    class Send
      include ActionView::Helpers::TextHelper

      delegate :user_data, to: Notifications
      delegate :comment_data, to: Notifications
      delegate :article_data, to: Notifications

      def self.call(...)
        new(...).call
      end

      def initialize(mention)
        @mention = mention
      end

      def call
        return if skip_notification?

        create_mention_notification!

      #   Send enhanced push notification
        send_push_notification
      end

      private

      attr_reader :mention

      def create_mention_notification!
        if (sql = Notifications.mention_insert_sql(mention: mention, now: Time.current))
          result = Notification.connection.exec_query(sql, "Notification Mention Insert")
          if result.rows.any?
            ActiveRecord.after_all_transactions_commit do
              Notification.schedule_cleanup_for(mention.user_id)
            end
          end
          return
        end

        legacy_create_notification
      end

      def legacy_create_notification
        Notification.create(
          user_id: mention.user_id,
          notifiable_id: mention.id,
          notifiable_type: "Mention",
          subforem_id: mention.mentionable.subforem_id,
          action: nil,
          json_data: json_data,
        )
      end

      def strip_html_tags(html)
        return "" if html.nil?

        ForemNative.full_sanitize(html) || strip_tags(html)
      end

      def skip_notification?
        mention.mentionable.score.negative? ||
          Spam::Handler.active_spam_reaction_for?(reactable: mention.mentionable)
      end

      def json_data
        data = { user: user_data(mention.mentionable.user) }

        case mention.mentionable_type
        when "Comment"
          data[:comment] = comment_data(mention.mentionable)
        when "Article"
          data[:article] = article_data(mention.mentionable)
        end

        data
      end

      def send_push_notification
        payload_builder = PushNotifications::Payload::MentionPayload.new(mention)

        PushNotifications::UnifiedNotifier.call(
          user_ids: [mention.user_id],
          payload_builder: payload_builder,
          preference_key: :mobile_mention_notifications,
        )
      end
    end
  end
end
