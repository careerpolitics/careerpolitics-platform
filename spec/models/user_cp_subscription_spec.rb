require "rails_helper"

RSpec.describe User, "CP++ subscription records" do
  let(:user) { create(:user) }

  it "keeps payment records when the user is deleted" do
    subscription = create(:cp_subscription, user: user)
    payment = create(:cp_payment, cp_subscription: subscription, user: user)

    user.destroy!

    expect(subscription.reload.user_id).to be_nil
    expect(payment.reload.user_id).to be_nil
  end
end
