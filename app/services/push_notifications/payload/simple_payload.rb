# frozen_string_literal: true

module PushNotifications
  module Payload
    # A push with a title, a text and a page to open (digests, reminders, new tests and posts)
    class SimplePayload < BasePayload
      def initialize(type, title:, body:, path:, target_type:, target_id:, group_key: nil, image_url: nil, actor: nil)
        super(type)
        @title = title
        @body = body
        @path = path
        @target_type = target_type
        @target_id = target_id
        @group_key = group_key
        @image_url = image_url
        @actor = actor
      end

      def build
        base_payload(
          title: @title,
          body: @body,
          target: build_target(type: @target_type, id: @target_id, title: @title, url: build_url(@path)),
          actor: @actor && build_actor(@actor),
          group_key: @group_key,
          image_url: @image_url,
        )
      end
    end
  end
end
