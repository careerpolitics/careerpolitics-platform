module Subscriptions
  # Google voided a Play purchase (refunded, charged back or revoked): like a full Razorpay refund, the period ends
  # and CP++ goes, unless another subscription is current
  module VoidPlayPurchase
    module_function

    def call(purchase_token)
      subscription = CpSubscription.find_by(play_purchase_token: purchase_token.to_s)
      return unless subscription

      subscription.cp_payments.update_all(status: CpPayment.statuses[:refunded], updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
      subscription.update!(status: :cancelled, cancelled_at: Time.current) if subscription.active? || subscription.pending?
      Subscriptions::RevokeAccess.call(subscription.user, except: subscription)
    end
  end
end
