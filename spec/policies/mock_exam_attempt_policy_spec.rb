require "rails_helper"

RSpec.describe MockExamAttemptPolicy, type: :policy do
  subject { described_class.new(user, MockExamAttempt) }

  context "when user is not signed in" do
    let(:user) { nil }

    it { within_block_is_expected.to raise_error(Pundit::NotAuthorizedError) }
  end

  context "when user is signed in" do
    let(:user) { create(:user) }

    # Free users: 2 new tests a day (FREE_DAILY_ATTEMPTS)
    context "when user has no CP++ access" do
      it { is_expected.to permit_actions(%i[create]) }

      context "when they have taken 2 tests today" do
        before { create_list(:mock_exam_attempt, 2, user: user) }

        it { is_expected.to forbid_actions(%i[create]) }
      end
    end

    context "when user is a paying premium subscriber" do
      before do
        user.add_role("base_subscriber")
        user.update!(current_subscriber_status: :paying_subscription)
      end

      it { is_expected.to permit_actions(%i[create]) }
    end

    context "with a daily limit for free users" do
      before do
        stub_const("MockExamAttemptPolicy::FREE_DAILY_ATTEMPTS", 1)
        create(:mock_exam_attempt, user: user)
      end

      it { is_expected.to forbid_actions(%i[create]) }

      it "doesn't limit CP++ members" do
        user.add_role("base_subscriber")
        user.update!(current_subscriber_status: :paying_subscription)

        expect(described_class.new(user, MockExamAttempt)).to permit_actions(%i[create])
      end
    end

    context "when user is suspended" do
      let(:user) { create(:user, :suspended) }

      it { within_block_is_expected.to raise_error(Pundit::NotAuthorizedError) }
    end
  end

  describe "#daily_attempts_remaining" do
    let(:user) { create(:user) }
    let(:policy) { described_class.new(user, MockExamAttempt) }

    it "is 2 a day for free users" do
      expect(policy.daily_attempts_remaining).to eq(2)
    end

    it "is nil (unlimited) for CP++ members" do
      user.add_role("base_subscriber")
      user.update!(current_subscriber_status: :paying_subscription)

      expect(described_class.new(user, MockExamAttempt).daily_attempts_remaining).to be_nil
    end

    it "counts today's attempts against the limit" do
      stub_const("MockExamAttemptPolicy::FREE_DAILY_ATTEMPTS", 2)
      create(:mock_exam_attempt, user: user)

      expect(policy.daily_attempts_remaining).to eq(1)
    end
  end
end
