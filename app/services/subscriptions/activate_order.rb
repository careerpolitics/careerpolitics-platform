module Subscriptions
  # Turns a paid Razorpay order into CP++. Called by the browser after checkout (confirm, signature checked there)
  # and by Razorpay's webhook (payment.captured / order.paid), whichever arrives first; the second finds it done.
  # The plan and amount come from the pending subscription saved when the order was created, never from the request.
  class ActivateOrder
    Result = Struct.new(:status, :subscription, keyword_init: true) do
      def ok? = %i[activated already_active].include?(status)
    end

    def self.call(...)
      new(...).call
    end

    # [user] when called for the signed-in person (confirm): the order must be theirs
    # [amount_paise] when Razorpay reports it (webhook): must match the order
    def initialize(order_id:, payment_id:, user: nil, amount_paise: nil, method_type: nil)
      @order_id = order_id.to_s
      @payment_id = payment_id.to_s
      @user = user
      @amount_paise = amount_paise
      @method_type = method_type
    end

    def call
      subscription = CpSubscription.find_by(razorpay_order_id: @order_id) || subscription_from_razorpay
      return Result.new(status: :unknown_order) unless subscription&.user
      return Result.new(status: :wrong_user, subscription: subscription) if @user && subscription.user_id != @user.id
      if @amount_paise && @amount_paise.to_i != subscription.amount_cents.to_i
        Rails.logger.error("[Razorpay] Amount mismatch for #{@order_id}: #{@amount_paise} paid, #{subscription.amount_cents} expected")
        return Result.new(status: :amount_mismatch, subscription: subscription)
      end

      activated = false
      CpSubscription.transaction do
        subscription.lock!
        if subscription.pending?
          activate(subscription)
          activated = true
        end
        record_payment(subscription)
      end
      grant_access(subscription.user) if activated

      Result.new(status: activated ? :activated : :already_active, subscription: subscription)
    end

    private

    def activate(subscription)
      user = subscription.user
      now = Time.current
      user.cp_subscriptions.trial.update_all(status: :expired, cancelled_at: now) # rubocop:disable Rails/SkipsModelValidations
      # A renewal bought before the current period ends starts when it ends
      starts = [now, user.cp_subscriptions.active.where.not(id: subscription.id).maximum(:current_period_end)].compact.max
      subscription.update!(status: :active, current_period_start: starts,
                           current_period_end: starts + CpSubscription.plan_length(subscription.plan_type))
    end

    def record_payment(subscription)
      return if @payment_id.blank?

      payment = CpPayment.find_or_initialize_by(razorpay_payment_id: @payment_id)
      payment.cp_subscription ||= subscription
      payment.user ||= subscription.user
      payment.amount_cents = @amount_paise || payment.amount_cents || subscription.amount_cents
      payment.currency ||= subscription.currency || "INR"
      payment.status ||= :captured
      payment.paid_at ||= Time.current
      payment.method_type = @method_type if @method_type.present?
      payment.save!
    end

    def grant_access(user)
      user.add_role("base_subscriber") unless user.base_subscriber?
      user.update(current_subscriber_status: :paying_subscription)
      user.touch
      user.profile&.touch
      NotifyMailer.with(user: user).base_subscriber_role_email.deliver_later
    end

    # Orders created before pending subscriptions existed: read the order from Razorpay (plan and user in its notes,
    # checked against its amount)
    def subscription_from_razorpay
      order = Subscriptions::RazorpayOrders.fetch(@order_id)
      return unless order.is_a?(Hash)

      owner = User.find_by(id: order.dig("notes", "user_id"))
      return unless owner

      plan = plan_matching(order)
      owner.cp_subscriptions.create!(status: :pending, provider: "razorpay", razorpay_order_id: @order_id,
                                     plan_type: plan, amount_cents: order["amount"].to_i, currency: order["currency"] || "INR")
    rescue ActiveRecord::RecordNotUnique
      CpSubscription.find_by(razorpay_order_id: @order_id)
    end

    # The plan whose price is the amount paid (the plan in the notes only when it matches)
    def plan_matching(order)
      paid = order["amount"].to_i
      noted = CpSubscription.plan_for(order.dig("notes", "plan_type"))
      return noted if CpSubscription.amount_for(noted).to_i == paid

      CpSubscription::PLANS.keys.find { |plan| CpSubscription.amount_for(plan).to_i == paid } || noted
    end
  end
end
