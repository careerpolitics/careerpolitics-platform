require "rails_helper"

RSpec.describe Subscriptions::ActivatePlayPurchase do
  let(:user) { create(:user) }
  let(:token) { "play-token-#{SecureRandom.hex(6)}" }
  let(:purchase) do
    {
      "purchaseState" => Payments::GooglePlay::PURCHASED,
      "consumptionState" => Payments::GooglePlay::NOT_CONSUMED,
      "orderId" => "GPA.3300-1111-2222-33333",
      "purchaseTimeMillis" => (Time.current.to_i * 1000).to_s,
      "obfuscatedExternalAccountId" => Payments::GooglePlay.account_id(user)
    }
  end

  before do
    allow(Payments::GooglePlay).to receive(:product_purchase).and_return(purchase)
    allow(Subscriptions::ConsumePlayPurchaseWorker).to receive(:perform_async)
  end

  def call(**options)
    described_class.call(product_id: "cp_plus_monthly", purchase_token: token, **options)
  end

  it "activates CP++ for the account the purchase was made for" do
    result = call(user: user, price_micros: 99_000_000, currency: "inr")

    expect(result.status).to eq(:activated)
    subscription = result.subscription
    expect(subscription).to have_attributes(provider: "google_play", status: "active", plan_type: "monthly",
                                            play_purchase_token: token, play_product_id: "cp_plus_monthly",
                                            amount_cents: 9900, currency: "INR")
    expect(subscription.current_period_end).to be_within(1.minute).of(1.month.from_now)
    expect(user.reload).to be_base_subscriber
    expect(user.cp_payments.last).to have_attributes(play_order_id: "GPA.3300-1111-2222-33333",
                                                      method_type: "google_play", amount_cents: 9900)
    expect(Subscriptions::ConsumePlayPurchaseWorker).to have_received(:perform_async).with("cp_plus_monthly", token)
  end

  it "uses the plan's price when the app didn't send Play's" do
    result = described_class.call(product_id: "cp_plus_yearly", purchase_token: token, user: user)

    expect(result.subscription).to have_attributes(plan_type: "yearly",
                                                   amount_cents: CpSubscription.amount_for("yearly"))
    expect(result.subscription.current_period_end).to be_within(1.minute).of(12.months.from_now)
  end

  it "does it once when the app and Play's notification both report the purchase" do
    call(user: user)
    second = call

    expect(second.status).to eq(:already_active)
    expect(user.cp_subscriptions.count).to eq(1)
    expect(user.cp_payments.count).to eq(1)
  end

  it "starts a renewal when the current period ends" do
    current = create(:cp_subscription, user: user, current_period_end: 5.days.from_now)

    result = call(user: user)

    expect(result.subscription.current_period_start).to be_within(1.second).of(current.current_period_end)
  end

  it "ends a running trial" do
    trial = create(:cp_subscription, :trial, user: user)

    call(user: user)

    expect(trial.reload).to be_expired
  end

  it "finds the account from the purchase when the app never reported it" do
    result = call

    expect(result.status).to eq(:activated)
    expect(result.subscription.user).to eq(user)
  end

  it "refuses a purchase made for another account" do
    other = create(:user)

    result = call(user: other)

    expect(result.status).to eq(:wrong_user)
    expect(other.reload).not_to be_base_subscriber
    expect(CpSubscription.where(play_purchase_token: token)).to be_empty
  end

  it "refuses an account id that doesn't check out" do
    purchase["obfuscatedExternalAccountId"] = "#{user.id}.0000000000000000"

    expect(call.status).to eq(:unknown_account)
  end

  it "waits for a pending payment" do
    purchase["purchaseState"] = Payments::GooglePlay::PENDING

    expect(call(user: user).status).to eq(:pending)
    expect(user.cp_subscriptions).to be_empty
  end

  it "refuses cancelled and unknown purchases" do
    purchase["purchaseState"] = Payments::GooglePlay::CANCELLED
    expect(call(user: user).status).to eq(:cancelled)

    allow(Payments::GooglePlay).to receive(:product_purchase).and_return(nil)
    expect(call(user: user).status).to eq(:invalid)
  end

  it "ignores products that aren't CP++" do
    result = described_class.call(product_id: "coins_100", purchase_token: token, user: user)

    expect(result.status).to eq(:unknown_product)
    expect(Payments::GooglePlay).not_to have_received(:product_purchase)
  end

  it "doesn't consume a purchase that is already consumed" do
    purchase["consumptionState"] = 1

    call(user: user)

    expect(Subscriptions::ConsumePlayPurchaseWorker).not_to have_received(:perform_async)
  end

  it "doesn't give CP++ again for a refunded purchase" do
    call(user: user)
    Subscriptions::VoidPlayPurchase.call(token)

    result = call(user: user)

    expect(result.status).to eq(:cancelled)
    expect(result.subscription.reload).to be_cancelled
    expect(user.reload).not_to be_base_subscriber
  end
end
