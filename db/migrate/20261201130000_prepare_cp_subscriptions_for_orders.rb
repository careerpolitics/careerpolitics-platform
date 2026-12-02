# CP++ payments: renewal reminders, and payment records kept (user id cleared) when a user is deleted
class PrepareCpSubscriptionsForOrders < ActiveRecord::Migration[8.0]
  def change
    add_column :cp_subscriptions, :renewal_reminder_sent_at, :datetime
    change_column_null :cp_subscriptions, :user_id, true
    change_column_null :cp_payments, :user_id, true
  end
end
