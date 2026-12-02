require "rails_helper"

RSpec.describe User, "#trusted_subscriber?" do
  let(:user) { create(:user) }

  it "is true for paid (or admin-given) CP++" do
    user.add_role("base_subscriber")
    user.update!(current_subscriber_status: :paying_subscription)

    expect(user).to be_trusted_subscriber
  end

  it "is false during a free trial (no spam / ranking exemptions)" do
    user.add_role("base_subscriber")
    user.update!(current_subscriber_status: :trial_subscription)

    expect(user).not_to be_trusted_subscriber
  end

  it "keeps payment records when the user is deleted" do
    subscription = create(:cp_subscription, user: user)
    payment = create(:cp_payment, cp_subscription: subscription, user: user)

    user.destroy!

    expect(subscription.reload.user_id).to be_nil
    expect(payment.reload.user_id).to be_nil
  end
end
