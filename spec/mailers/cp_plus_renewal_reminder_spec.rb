require "rails_helper"

RSpec.describe NotifyMailer, "#cp_plus_renewal_reminder_email" do
  let(:user) { create(:user) }
  let(:subscription) { create(:cp_subscription, user: user, current_period_end: Time.zone.local(2026, 12, 4, 10)) }
  let(:email) { described_class.with(user: user, subscription: subscription).cp_plus_renewal_reminder_email }

  it "tells the member when CP++ ends and links to renewing" do
    expect(email.to).to eq([user.email])
    expect(email.subject).to include("CP++ membership ends on")
    expect(email.html_part.body.to_s).to include("/razorpay_subscriptions/new")
  end
end
