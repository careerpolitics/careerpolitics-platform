module Subscriptions
  # A Play real-time notification said a CP++ purchase completed (also one that was pending, e.g. paid in cash at a
  # shop): grant it even if the app never reported it. Retried while Google can't be reached.
  class SyncPlayPurchaseWorker
    include Sidekiq::Job

    sidekiq_options queue: :high_priority, retry: 10, lock: :until_executed

    def perform(product_id, purchase_token)
      result = Subscriptions::ActivatePlayPurchase.call(product_id: product_id, purchase_token: purchase_token)
      Rails.logger.info("[GooglePlay] Notification for #{product_id}: #{result.status}")
    end
  end
end
