# frozen_string_literal: true

module PushNotifications
  module Payload
    class BasePayload
      include ActionView::Helpers::TextHelper
      include ActionView::Helpers::SanitizeHelper

      attr_reader :notification_type

      def initialize(notification_type)
        @notification_type = notification_type.to_sym
      end

      def build
        raise NotImplementedError, "Subclasses must implement #build"
      end

      protected

      def config
        @config ||= PushNotifications::NotificationTypes.config(notification_type)
      end

      # group_key: notifications with the same key are shown together by the app (one conversation per post,
      #   one updating notification per reacted post); by default the post the target belongs to.
      # silent: the app updates the notification without sound or vibration (more reactions on the same post).
      # collapse_key: FCM keeps only the latest message with this key while the device is offline.
      # image_url: a picture shown in the expanded notification (a post's cover image)
      def base_payload(title:, body:, target:, actor: nil, action_context: {}, group_key: nil, silent: false,
                       collapse_key: nil, image_url: nil)
        payload = {
          notification_type: notification_type.to_s,
          category: config[:category].to_s,
          priority: config[:priority].to_s,
          title: title.to_s,
          body: truncate_body(body).to_s,
          channel: config[:channel].to_s,
          icon: config[:icon].to_s,
          color: config[:color].to_s,
          timestamp: Time.current.to_i.to_s,
          url: target&.dig(:url).to_s
        }

        payload[:actor] = actor.to_json if actor.present?
        payload[:target] = target.to_json if target.present?
        payload[:action_context] = action_context.to_json if action_context.present?

        if group_key.present?
          payload[:group_key] = group_key.to_s
        elsif config[:groupable] && target.present?
          payload[:group_key] = default_group_key(target, action_context).to_s
        end
        payload[:silent] = "true" if silent
        payload[:image_url] = image_url.to_s if image_url.present?
        payload[:collapse_key] = collapse_key.to_s if collapse_key.present?

        if config[:actions].present?
          payload[:actions] = build_actions.to_json
        end

        payload
      end


      def build_actor(user)
        return nil unless user

        {
          id: user.id,
          username: user.username,
          name: user.name,
          # The app shows it at up to 192 px (notification icon, conversation avatar)
          avatar_url: user.profile_image_url_for(length: 192)
        }
      end

      def build_target(type:, id:, title:, url:)
        {
          type: type,
          id: id,
          title: title,
          url: url
        }
      end

      def truncate_body(body, length: 200)
        strip_tags(body.to_s).strip.truncate(length)
      end

      # Comments and mentions in the same post form one conversation in the app
      def default_group_key(target, action_context)
        article_id = action_context.is_a?(Hash) && action_context[:article_id]
        article_id.present? ? "article_#{article_id}" : generate_group_key(target)
      end

      def generate_group_key(target)
        return nil unless target.is_a?(Hash)

        case target[:type]
        when "Article"
          "article_#{target[:id]}"
        when "Comment"
          "comment_#{target[:id]}"
        else
          "general_#{target[:id]}"
        end
      end

      def build_actions
        config[:actions].map do |action_id|
          build_action(action_id)
        end.compact
      end

      def build_action(action_id)
        case action_id
        when :reply
          { id: "reply", label: "Reply", type: "text_input", icon: "reply" }
        when :like
          { id: "like", label: "Like", type: "button", icon: "heart" }
        when :view
          { id: "view", label: "View", type: "navigation", icon: "open" }
        when :mark_read
          { id: "mark_read", label: "Mark as read", type: "button", icon: "check" }
        when :follow_back
          { id: "follow_back", label: "Follow back", type: "button", icon: "person_add" }
        when :view_profile
          { id: "view_profile", label: "View profile", type: "navigation", icon: "person" }
        when :view_badges
          { id: "view_badges", label: "View badges", type: "navigation", icon: "badge" }
        when :view_stats
          { id: "view_stats", label: "View stats", type: "navigation", icon: "chart" }
        end
      end

      def build_url(path)
        URL.url(path)
      end
    end
  end
end
