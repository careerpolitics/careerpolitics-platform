require "rails_helper"

RSpec.describe Payments::GooglePlay do
  let(:user) { create(:user) }
  let(:key) { OpenSSL::PKey::RSA.new(2048) }
  let(:service_account) { { client_email: "play@example.iam.gserviceaccount.com", private_key: key.to_pem }.to_json }
  let(:purchase_url) do
    "#{described_class::API_URL}/com.murari.careerpolitics/purchases/products/cp_plus_monthly/tokens/token-1"
  end

  before do
    allow(ApplicationConfig).to receive(:[]).and_call_original
    allow(ApplicationConfig).to receive(:[]).with("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON").and_return(service_account)
    allow(ApplicationConfig).to receive(:[]).with("GOOGLE_PLAY_PACKAGE_NAME").and_return(nil)
    allow(Rails.cache).to receive(:read).and_call_original
    allow(Rails.cache).to receive(:read).with(described_class::ACCESS_TOKEN_CACHE_KEY).and_return(nil)
    stub_request(:post, described_class::TOKEN_URL)
      .to_return(status: 200, body: { access_token: "ya29.token", expires_in: 3600 }.to_json)
  end

  describe ".account_id / .user_for_account_id" do
    it "finds the user again from the account id" do
      expect(described_class.user_for_account_id(described_class.account_id(user))).to eq(user)
    end

    it "fits Play's 64 characters" do
      expect(described_class.account_id(user).length).to be <= 64
    end

    it "refuses an account id made up for another user" do
      other = create(:user)
      forged = "#{other.id}.#{described_class.account_id(user).split('.').last}"

      expect(described_class.user_for_account_id(forged)).to be_nil
      expect(described_class.user_for_account_id("")).to be_nil
      expect(described_class.user_for_account_id(other.id.to_s)).to be_nil
    end
  end

  describe ".product_purchase" do
    it "reads the purchase with the service account's token" do
      stub = stub_request(:get, purchase_url)
        .with(headers: { "Authorization" => "Bearer ya29.token" })
        .to_return(status: 200, body: { purchaseState: 0, consumptionState: 0, orderId: "GPA.1" }.to_json)

      purchase = described_class.product_purchase("cp_plus_monthly", "token-1")

      expect(stub).to have_been_requested
      expect(purchase).to include("purchaseState" => 0, "orderId" => "GPA.1")
    end

    it "is nil for a purchase Google doesn't know" do
      stub_request(:get, purchase_url).to_return(status: 404, body: "{}")

      expect(described_class.product_purchase("cp_plus_monthly", "token-1")).to be_nil
    end

    it "raises when Google can't be asked (worth retrying)" do
      stub_request(:get, purchase_url).to_return(status: 503, body: "")

      expect { described_class.product_purchase("cp_plus_monthly", "token-1") }.to raise_error(described_class::Error)
    end

    it "raises when the service account isn't set up" do
      allow(ApplicationConfig).to receive(:[]).with("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON").and_return(nil)

      expect { described_class.product_purchase("cp_plus_monthly", "token-1") }.to raise_error(described_class::Error)
    end
  end

  describe ".consume" do
    it "consumes the purchase" do
      stub = stub_request(:post, "#{purchase_url}:consume").to_return(status: 200, body: "")

      expect(described_class.consume("cp_plus_monthly", "token-1")).to eq({})
      expect(stub).to have_been_requested
    end
  end
end
