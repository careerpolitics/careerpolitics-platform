module Subscriptions
  # Consumes a Play purchase once CP++ is granted for it: the person can buy the next period, and Google doesn't
  # refund it (purchases neither acknowledged nor consumed within 3 days are refunded). Retried while Google can't be
  # reached (20 retries: about 6 days of Sidekiq's backoff, past those 3 days); the app also reports unconsumed
  # purchases again at its next start.
  class ConsumePlayPurchaseWorker
    include Sidekiq::Job

    sidekiq_options queue: :high_priority, retry: 20, lock: :until_executed

    def perform(product_id, purchase_token)
      subscription = CpSubscription.find_by(play_purchase_token: purchase_token)
      # Only purchases CP++ was granted for
      return unless subscription && (subscription.active? || subscription.expired?)

      purchase = Payments::GooglePlay.product_purchase(product_id, purchase_token)
      return unless purchase
      return unless purchase["purchaseState"].to_i == Payments::GooglePlay::PURCHASED
      return unless purchase["consumptionState"].to_i == Payments::GooglePlay::NOT_CONSUMED

      Payments::GooglePlay.consume(product_id, purchase_token)
    end
  end
end
