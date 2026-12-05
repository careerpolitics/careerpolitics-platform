module Subscriptions
  # Starting a paid CP++ period, the same for every way of paying (Razorpay order, Google Play purchase)
  module StartPeriod
    module_function

    # Inside a transaction, with the subscription locked. A trial ends; a period bought before the current one is
    # over (a renewal) starts when it ends.
    def activate!(subscription)
      user = subscription.user
      now = Time.current
      user.cp_subscriptions.trial.update_all(status: :expired, cancelled_at: now) # rubocop:disable Rails/SkipsModelValidations
      starts = [now, user.cp_subscriptions.active.where.not(id: subscription.id).maximum(:current_period_end)].compact.max
      subscription.update!(status: :active, current_period_start: starts,
                           current_period_end: starts + CpSubscription.plan_length(subscription.plan_type))
    end

    # After the transaction: CP++ itself, and the welcome email
    def grant_access(user)
      user.add_role("base_subscriber") unless user.base_subscriber?
      user.update(current_subscriber_status: :paying_subscription)
      user.touch
      user.profile&.touch
      NotifyMailer.with(user: user).base_subscriber_role_email.deliver_later
    end
  end
end
