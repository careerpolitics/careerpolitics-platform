module PushNotifications
  class Send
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

      # perform_in(30.seconds) is key: The background worker will execute Rpush.push which will send out all
      # pending notifications. This means we don't need to run it for every PN. PushNotifications::DeliverWorker
      # has a constraint that will execute the job only once (30 seconds from now). So if we need to send 1 PN
      # every 5 seconds we only execute this once every 30s (no duplicate/unnecessary processing).
      # If no PNs are scheduled to be sent for a 6h span then 0 jobs are executed.
      PushNotifications::DeliverWorker.perform_in(30.seconds) if relation.any?
    end
  end
end
