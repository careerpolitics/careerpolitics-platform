# CP++ bought in the Android app through Google Play: the purchase token identifies the purchase (one per
# subscription row), the Play order id each payment
class AddGooglePlayToCpSubscriptions < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_column :cp_subscriptions, :play_purchase_token, :string
    add_column :cp_subscriptions, :play_product_id, :string
    add_index :cp_subscriptions, :play_purchase_token, unique: true, where: "play_purchase_token IS NOT NULL",
                                                       algorithm: :concurrently

    add_column :cp_payments, :play_order_id, :string
    add_index :cp_payments, :play_order_id, unique: true, where: "play_order_id IS NOT NULL", algorithm: :concurrently
  end
end
