require "rails_helper"

RSpec.describe "PlayPurchases" do
  let(:user) { create(:user) }
  let(:app_headers) { { "X-CareerPolitics-App" => "1" } }
  let(:params) { { product_id: "cp_plus_monthly", purchase_token: "play-token", price_micros: 99_000_000, currency: "INR" } }
  let(:subscription) { build_stubbed(:cp_subscription, user: user) }

  def report(headers: app_headers)
    post play_purchases_path, params: params, headers: headers, as: :json
  end

  def result(status)
    Subscriptions::ActivatePlayPurchase::Result.new(status: status, subscription: subscription)
  end

  context "when signed in" do
    before { sign_in user }

    it "activates the purchase for the signed-in user" do
      allow(Subscriptions::ActivatePlayPurchase).to receive(:call).and_return(result(:activated))

      report

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["status"]).to eq("activated")
      expect(Subscriptions::ActivatePlayPurchase).to have_received(:call).with(
        hash_including(product_id: "cp_plus_monthly", purchase_token: "play-token", user: user),
      )
    end

    it "refuses requests without the app header" do
      allow(Subscriptions::ActivatePlayPurchase).to receive(:call)

      report(headers: {})

      expect(response).to have_http_status(:forbidden)
      expect(Subscriptions::ActivatePlayPurchase).not_to have_received(:call)
    end

    it "refuses requests from another site" do
      allow(Subscriptions::ActivatePlayPurchase).to receive(:call)

      report(headers: app_headers.merge("Origin" => "https://evil.example"))

      expect(response).to have_http_status(:forbidden)
    end

    it "answers pending, wrong account and invalid purchases" do
      allow(Subscriptions::ActivatePlayPurchase).to receive(:call).and_return(result(:pending))
      report
      expect(response).to have_http_status(:accepted)

      allow(Subscriptions::ActivatePlayPurchase).to receive(:call).and_return(result(:wrong_user))
      report
      expect(response).to have_http_status(:conflict)

      allow(Subscriptions::ActivatePlayPurchase).to receive(:call).and_return(result(:invalid))
      report
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "asks the app to try again when Google can't be reached" do
      allow(Subscriptions::ActivatePlayPurchase).to receive(:call).and_raise(Payments::GooglePlay::Error, "HTTP 503")

      report

      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body["status"]).to eq("unavailable")
    end
  end

  it "needs a signed-in user" do
    allow(Subscriptions::ActivatePlayPurchase).to receive(:call)

    report

    expect(response).not_to have_http_status(:ok)
    expect(Subscriptions::ActivatePlayPurchase).not_to have_received(:call)
  end
end
