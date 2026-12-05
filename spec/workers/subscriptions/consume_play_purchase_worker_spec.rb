require "rails_helper"

RSpec.describe Subscriptions::ConsumePlayPurchaseWorker do
  let(:subscription) do
    create(:cp_subscription, provider: "google_play", razorpay_order_id: nil, play_purchase_token: "play-token",
                             play_product_id: "cp_plus_monthly")
  end
  let(:purchase) do
    { "purchaseState" => Payments::GooglePlay::PURCHASED, "consumptionState" => Payments::GooglePlay::NOT_CONSUMED }
  end

  before do
    allow(Payments::GooglePlay).to receive(:product_purchase).and_return(purchase)
    allow(Payments::GooglePlay).to receive(:consume).and_return({})
  end

  it "consumes a purchase CP++ was granted for" do
    subscription
    described_class.new.perform("cp_plus_monthly", "play-token")

    expect(Payments::GooglePlay).to have_received(:consume).with("cp_plus_monthly", "play-token")
  end

  it "leaves purchases that weren't granted, or are already consumed" do
    described_class.new.perform("cp_plus_monthly", "unknown-token")

    subscription
    purchase["consumptionState"] = 1
    described_class.new.perform("cp_plus_monthly", "play-token")

    expect(Payments::GooglePlay).not_to have_received(:consume)
  end

  it "lets Sidekiq retry while Google can't be reached" do
    subscription
    allow(Payments::GooglePlay).to receive(:consume).and_raise(Payments::GooglePlay::Error, "HTTP 503")

    expect { described_class.new.perform("cp_plus_monthly", "play-token") }.to raise_error(Payments::GooglePlay::Error)
  end
end
