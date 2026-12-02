module Subscriptions
  # Hourly: ends paid periods that are over (CP++ goes unless renewed), ends overdue trials, reminds before the
  # end, and closes orders that were never paid
  class ExpireLapsedWorker
    include Sidekiq::Job

    sidekiq_options queue: :medium_priority, retry: 3, lock: :until_executed

    PENDING_TTL = 7.days

    def perform
      CpSubscription.lapsed.includes(:user).find_each do |subscription|
        subscription.update!(status: :expired)
        Subscriptions::RevokeAccess.call(subscription.user, except: subscription)
      end
      Subscriptions::ExpireTrialsWorker.new.perform
      send_renewal_reminders
      CpSubscription.pending.where(created_at: ...PENDING_TTL.ago).update_all(status: :cancelled, cancelled_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end

    private

    def send_renewal_reminders
      CpSubscription.active.where(renewal_reminder_sent_at: nil)
        .where(current_period_end: Time.current..CpSubscription::REMINDER_BEFORE.from_now)
        .includes(:user).find_each do |subscription|
          user = subscription.user
          next unless user
          # Already renewed: a later period follows this one
          next if user.cp_subscriptions.active.exists?(["current_period_end > ?", subscription.current_period_end])

          NotifyMailer.with(user: user, subscription: subscription).cp_plus_renewal_reminder_email.deliver_later
          subscription.update_column(:renewal_reminder_sent_at, Time.current) # rubocop:disable Rails/SkipsModelValidations
        end
    end
  end
end
