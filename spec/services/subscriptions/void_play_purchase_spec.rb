require "rails_helper"

RSpec.describe Subscriptions::VoidPlayPurchase do
  let(:user) { create(:user) }
  let!(:subscription) do
    create(:cp_subscription, user: user, provider: "google_play", razorpay_order_id: nil,
                             play_purchase_token: "play-token", play_product_id: "cp_plus_monthly")
  end
  let!(:payment) { create(:cp_payment, cp_subscription: subscription, razorpay_payment_id: nil, play_order_id: "GPA.1") }

  before { user.add_role("base_subscriber") }

  it "ends the period, marks the payment refunded and takes CP++ away" do
    described_class.call("play-token")

    expect(subscription.reload).to be_cancelled
    expect(payment.reload).to be_refunded
    expect(user.reload).not_to be_base_subscriber
  end

  it "keeps CP++ when another subscription is still current" do
    create(:cp_subscription, user: user, current_period_end: 20.days.from_now)

    described_class.call("play-token")

    expect(subscription.reload).to be_cancelled
    expect(user.reload).to be_base_subscriber
  end

  it "does nothing for a purchase it doesn't know" do
    expect { described_class.call("other-token") }.not_to(change { subscription.reload.status })
  end
end
