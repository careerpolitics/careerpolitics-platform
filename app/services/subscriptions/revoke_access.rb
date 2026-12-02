module Subscriptions
  # Takes CP++ away when a subscription ends, unless the person still has another current one (a renewal, say)
  module RevokeAccess
    module_function

    def call(user, except: nil)
      return unless user

      others = user.cp_subscriptions.current.where("current_period_end IS NULL OR current_period_end > ?", Time.current)
      others = others.where.not(id: except.id) if except
      return if others.exists?

      user.remove_role("base_subscriber")
      user.update(current_subscriber_status: :not_subscribed)
      user.touch
      user.profile&.touch
    end
  end
end
