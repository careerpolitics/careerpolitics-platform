require "rails_helper"

RSpec.describe Subscriptions::ExpireLapsedWorker do
  let(:user) { create(:user) }

  it "ends a paid period that's over and removes CP++" do
    subscription = create(:cp_subscription, user: user, current_period_end: 1.hour.ago)
    user.add_role("base_subscriber")

    described_class.new.perform

    expect(subscription.reload).to be_expired
    expect(user.reload.roles.pluck(:name)).not_to include("base_subscriber")
  end

  it "keeps CP++ when a renewal follows" do
    create(:cp_subscription, user: user, current_period_end: 1.hour.ago)
    create(:cp_subscription, user: user, current_period_start: 1.hour.ago, current_period_end: 1.month.from_now)
    user.add_role("base_subscriber")

    described_class.new.perform

    expect(user.reload.roles.pluck(:name)).to include("base_subscriber")
  end

  it "sends one renewal reminder a few days before the end" do
    subscription = create(:cp_subscription, user: user, current_period_end: 2.days.from_now)

    expect { 2.times { described_class.new.perform } }
      .to have_enqueued_mail(NotifyMailer, :cp_plus_renewal_reminder_email).once
    expect(subscription.reload.renewal_reminder_sent_at).to be_present
  end

  it "closes orders that were never paid" do
    pending = create(:cp_subscription, :pending, user: user, created_at: 8.days.ago)

    described_class.new.perform

    expect(pending.reload).to be_cancelled
  end
end
