require "rails_helper"

RSpec.describe "IncomingWebhooks::GooglePlayEventsController" do
  let(:push_token) { "rtdn-secret" }

  before do
    allow(IncomingWebhooks::GooglePlayEventsController).to receive(:push_token).and_return(push_token)
    allow(Subscriptions::SyncPlayPurchaseWorker).to receive(:perform_async)
    allow(Subscriptions::VoidPlayPurchase).to receive(:call)
  end

  def push(notification, token: push_token)
    body = { message: { data: Base64.strict_encode64(notification.to_json), messageId: "1" },
             subscription: "projects/cp/subscriptions/play" }
    post "/incoming_webhooks/google_play_events?token=#{token}", params: body, as: :json
  end

  def notification(**content)
    { version: "1.0", packageName: "com.murari.careerpolitics", eventTimeMillis: "1764900000000" }.merge(content)
  end

  it "refuses pushes without the secret" do
    push(notification(testNotification: { version: "1.0" }), token: "wrong")

    expect(response).to have_http_status(:forbidden)
  end

  it "syncs a completed CP++ purchase" do
    push(notification(oneTimeProductNotification: { version: "1.0", notificationType: 1,
                                                    purchaseToken: "play-token", sku: "cp_plus_monthly" }))

    expect(response).to have_http_status(:ok)
    expect(Subscriptions::SyncPlayPurchaseWorker).to have_received(:perform_async).with("cp_plus_monthly", "play-token")
  end

  it "ignores cancelled pending purchases and other products" do
    push(notification(oneTimeProductNotification: { notificationType: 2, purchaseToken: "t", sku: "cp_plus_monthly" }))
    push(notification(oneTimeProductNotification: { notificationType: 1, purchaseToken: "t", sku: "coins_100" }))

    expect(response).to have_http_status(:ok)
    expect(Subscriptions::SyncPlayPurchaseWorker).not_to have_received(:perform_async)
  end

  it "ends CP++ for a fully refunded purchase" do
    push(notification(voidedPurchaseNotification: { purchaseToken: "play-token", orderId: "GPA.1", productType: 2,
                                                    refundType: 1 }))

    expect(Subscriptions::VoidPlayPurchase).to have_received(:call).with("play-token")
  end

  it "keeps CP++ for a partial refund" do
    push(notification(voidedPurchaseNotification: { purchaseToken: "play-token", refundType: 2 }))

    expect(Subscriptions::VoidPlayPurchase).not_to have_received(:call)
  end

  it "acknowledges notifications for another app without acting on them" do
    push(notification(packageName: "com.example.other",
                      oneTimeProductNotification: { notificationType: 1, purchaseToken: "t", sku: "cp_plus_monthly" }))

    expect(response).to have_http_status(:ok)
    expect(Subscriptions::SyncPlayPurchaseWorker).not_to have_received(:perform_async)
  end
end
