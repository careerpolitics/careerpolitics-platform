module IncomingWebhooks
  # Google Play's real-time developer notifications, pushed by a Pub/Sub push subscription to
  # /incoming_webhooks/google_play_events?token=<GOOGLE_PLAY_RTDN_TOKEN>. The notification only says which purchase
  # changed; its state is always read from Google (ActivatePlayPurchase), so a forged one can't grant anything.
  class GooglePlayEventsController < ApplicationController
    skip_before_action :verify_authenticity_token

    # oneTimeProductNotification.notificationType
    ONE_TIME_PRODUCT_PURCHASED = 1
    # voidedPurchaseNotification.refundType: the whole purchase (2 = only part of the quantity)
    FULL_REFUND = 1

    def self.push_token
      ApplicationConfig["GOOGLE_PLAY_RTDN_TOKEN"]
    end

    def create
      head :forbidden and return unless valid_token?

      notification = decode(params.dig(:message, :data))
      # Pub/Sub retries anything but a 2xx: an unreadable or foreign message is acknowledged and dropped
      head :ok and return unless notification && notification["packageName"] == Payments::GooglePlay.package_name

      if (purchase = notification["oneTimeProductNotification"])
        handle_one_time_product(purchase)
      elsif (voided = notification["voidedPurchaseNotification"])
        handle_voided(voided)
      elsif notification["testNotification"]
        Rails.logger.info("[GooglePlay] Test notification received")
      end

      head :ok
    end

    private

    def valid_token?
      expected = self.class.push_token.to_s
      given = params[:token].to_s
      expected.present? && given.bytesize == expected.bytesize &&
        ActiveSupport::SecurityUtils.secure_compare(given, expected)
    end

    def decode(data)
      return if data.blank?

      JSON.parse(Base64.decode64(data.to_s))
    rescue JSON::ParserError
      nil
    end

    def handle_one_time_product(purchase)
      return unless purchase["notificationType"].to_i == ONE_TIME_PRODUCT_PURCHASED
      return unless CpSubscription.plan_for_play_product(purchase["sku"])
      return if purchase["purchaseToken"].blank?

      Subscriptions::SyncPlayPurchaseWorker.perform_async(purchase["sku"], purchase["purchaseToken"])
    end

    def handle_voided(voided)
      return if voided["purchaseToken"].blank?
      return unless voided["refundType"].to_i == FULL_REFUND

      Rails.logger.info("[GooglePlay] Purchase voided (order #{voided['orderId']})")
      Subscriptions::VoidPlayPurchase.call(voided["purchaseToken"])
    end
  end
end
