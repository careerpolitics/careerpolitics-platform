module Subscriptions
  # Turns a Google Play purchase from the Android app into CP++. Called when the app reports the purchase
  # (POST /play_purchases) and when Play's real-time notification about it arrives, whichever comes first; the second
  # finds it done. The purchase is always read from Google: its state, and the account it was bought for (the
  # obfuscated account id the app passed to Play, see Payments::GooglePlay.account_id). Once granted, the purchase is
  # consumed (ConsumePlayPurchaseWorker), so the next period can be bought.
  class ActivatePlayPurchase
    Result = Struct.new(:status, :subscription, keyword_init: true) do
      def ok? = %i[activated already_active].include?(status)
    end

    def self.call(...)
      new(...).call
    end

    # [user] when the signed-in person reports it (the app): the purchase must be theirs
    # [price_micros] / [currency] the price Play showed in the app, for the payment record only (Google's purchase
    # record has no price); the plan's Razorpay price when missing
    def initialize(product_id:, purchase_token:, user: nil, price_micros: nil, currency: nil)
      @product_id = product_id.to_s
      @purchase_token = purchase_token.to_s
      @user = user
      @price_micros = price_micros
      @currency = currency.to_s.upcase.presence
    end

    def call
      plan = CpSubscription.plan_for_play_product(@product_id)
      return Result.new(status: :unknown_product) if plan.nil? || @purchase_token.blank?

      existing = CpSubscription.find_by(play_purchase_token: @purchase_token)
      return Result.new(status: :wrong_user, subscription: existing) if existing && @user && existing.user_id != @user.id
      # Refunded or revoked (VoidPlayPurchase), or ended by the person: never granted again
      return Result.new(status: :cancelled, subscription: existing) if existing&.cancelled?

      purchase = Payments::GooglePlay.product_purchase(@product_id, @purchase_token)
      return Result.new(status: :invalid, subscription: existing) unless purchase

      case purchase["purchaseState"].to_i
      when Payments::GooglePlay::PENDING then return Result.new(status: :pending, subscription: existing)
      when Payments::GooglePlay::CANCELLED then return Result.new(status: :cancelled, subscription: existing)
      end

      owner = existing&.user || Payments::GooglePlay.user_for_account_id(purchase["obfuscatedExternalAccountId"])
      return Result.new(status: :unknown_account, subscription: existing) unless owner
      return Result.new(status: :wrong_user, subscription: existing) if @user && owner.id != @user.id

      activated = false
      subscription = existing || create_pending(owner, plan)
      CpSubscription.transaction do
        subscription.lock!
        if subscription.pending?
          Subscriptions::StartPeriod.activate!(subscription)
          activated = true
        end
        record_payment(subscription, purchase)
      end
      Subscriptions::StartPeriod.grant_access(owner) if activated
      if purchase["consumptionState"].to_i == Payments::GooglePlay::NOT_CONSUMED
        Subscriptions::ConsumePlayPurchaseWorker.perform_async(@product_id, @purchase_token)
      end

      Result.new(status: activated ? :activated : :already_active, subscription: subscription)
    end

    private

    # The app and Play's notification can arrive at the same moment: one creates the row, the other finds it
    def create_pending(owner, plan)
      owner.cp_subscriptions.create!(status: :pending, provider: "google_play", play_purchase_token: @purchase_token,
                                     play_product_id: @product_id, plan_type: plan,
                                     amount_cents: amount_cents(plan), currency: @currency || "INR")
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      CpSubscription.find_by!(play_purchase_token: @purchase_token)
    end

    # Micros (1/1,000,000 of the currency) to cents / paise
    def amount_cents(plan)
      micros = @price_micros.to_i
      micros.positive? ? micros / 10_000 : CpSubscription.amount_for(plan).to_i
    end

    def record_payment(subscription, purchase)
      order_id = purchase["orderId"].presence
      return unless order_id

      payment = CpPayment.find_or_initialize_by(play_order_id: order_id)
      payment.cp_subscription ||= subscription
      payment.user ||= subscription.user
      payment.amount_cents ||= subscription.amount_cents.to_i
      payment.currency = subscription.currency || "INR" if payment.new_record?
      payment.status ||= :captured
      payment.paid_at ||= purchase_time(purchase)
      payment.method_type = "google_play"
      payment.save!
    end

    def purchase_time(purchase)
      millis = purchase["purchaseTimeMillis"].to_i
      millis.positive? ? Time.zone.at(millis / 1000) : Time.current
    end
  end
end
