# CP++ bought in the Android app through Google Play: the app reports the purchase right after Play's purchase sheet,
# and again at its next start while Google still lists it as not consumed. Only from the app itself (AppOnlyRequest).
#
# POST /play_purchases {product_id, purchase_token, price_micros?, currency?}
#   200 {status: "activated" | "already_active", active_until}
#   202 {status: "pending"}: paid later (e.g. cash at a shop); Play's notification activates it then
#   409 {status: "wrong_user"}: bought for another CareerPolitics account
#   422 {status: "invalid" | "cancelled" | "unknown_product" | "unknown_account"}
#   503 {status: "unavailable"}: Google couldn't be asked; the app tries again later
class PlayPurchasesController < ApplicationController
  include AppOnlyRequest

  before_action :authenticate_user!

  def create
    result = Subscriptions::ActivatePlayPurchase.call(
      product_id: params.require(:product_id),
      purchase_token: params.require(:purchase_token),
      user: current_user,
      price_micros: params[:price_micros],
      currency: params[:currency],
    )
    Rails.logger.info("[GooglePlay] Purchase from the app (user #{current_user.id}): #{result.status}")
    render json: { status: result.status, active_until: active_until(result) }, status: http_status(result)
  rescue Payments::GooglePlay::Error => e
    Rails.logger.error("[GooglePlay] #{e.message}")
    render json: { status: "unavailable" }, status: :service_unavailable
  end

  private

  def active_until(result)
    return unless result.ok?

    current_user.cp_subscriptions.active.maximum(:current_period_end)&.iso8601
  end

  def http_status(result)
    return :ok if result.ok?

    case result.status
    when :pending then :accepted
    when :wrong_user then :conflict
    else :unprocessable_entity
    end
  end
end
