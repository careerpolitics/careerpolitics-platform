module PushNotifications
  class Send
    DELIVERY_DELAY = 2.seconds
    def self.call(user_ids:, body:, payload:, title: nil)
      new(user_ids: user_ids, body: body, payload: payload, title: title).call
    end

    def initialize(user_ids:, body:, payload:, title: nil)
      @user_ids = user_ids
      @body = body
      @payload = payload
      @title = title
    end

    def call
      relation = Device.where(user_id: @user_ids)

      title = @title || @payload[:title] || @payload["title"]
      relation.find_each do |device|
        device.create_notification(title, @body, @payload)
      rescue StandardError => e
        # One bad device (oversized payload, misconfigured app) must not stop the others
        Rails.logger.error("[PushNotifications] Device #{device.id}: #{e.class}: #{e.message}")
        Rails.error.report(e, handled: true, context: { device_id: device.id })
      end

      # The background worker runs Rpush.push, which sends out all pending notifications, so it doesn't need
      # to run for every PN: DeliverWorker's lock coalesces the jobs scheduled while one is waiting. A short
      # delay still batches notifications created together (one comment notifying many people) while
      # delivering within seconds. If no PNs are scheduled, no jobs run.
      PushNotifications::DeliverWorker.perform_in(DELIVERY_DELAY) if relation.any?
    end
  end
end
