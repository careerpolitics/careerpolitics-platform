require "rails_helper"

RSpec.describe "Devices" do
  let(:user) { create(:user) }
  let(:consumer_app) { create(:consumer_app) }

  before do
    sign_in user
  end

  describe "POST /users/devices" do
    context "when device persisted" do
      it "increases device count" do
        post devices_path, params: {
          token: "123",
          platform: "ios",
          app_bundle: consumer_app.app_bundle
        }
        expect(user.devices.count).to eq(1)
        expect(response).to have_http_status(:created)
      end
    end

    context "when device not persisted" do
      let(:params) do
        {
          token: "123",
          platform: "unknown",
          app_bundle: consumer_app.app_bundle
        }
      end

      it "does not increase device count" do
        post devices_path, params: params
        expect(user.devices.count).to eq(0)
      end

      it "returns an error" do
        post devices_path, params: params

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.body).to include("error")
      end
    end

    it "doesn't create apps it doesn't know" do
      post devices_path, params: { token: "123", platform: "android", app_bundle: "com.example.spam" }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(ConsumerApp.where(app_bundle: "com.example.spam")).to be_empty
      expect(user.devices).to be_empty
    end
  end

  describe "POST /users/devices/fcm_token" do
    let(:android_app) { create(:consumer_app, platform: :android, app_bundle: "com.murari.careerpolitics") }
    let(:params) { { fcm_token: "token-a", app_bundle: android_app.app_bundle, platform: "android" } }

    it "registers the device for the signed-in user" do
      post fcm_token_devices_path, params: params

      expect(response).to have_http_status(:ok)
      expect(user.devices.pluck(:token)).to eq(["token-a"])
      expect(response.parsed_body["device_id"]).to eq(user.devices.first.id)
    end

    it "keeps one device per token when the same phone registers again" do
      2.times { post fcm_token_devices_path, params: params }

      expect(Device.where(token: "token-a").count).to eq(1)
    end

    it "keeps the user's other devices (one row per phone)" do
      post fcm_token_devices_path, params: params
      post fcm_token_devices_path, params: params.merge(fcm_token: "token-b")

      expect(user.devices.pluck(:token)).to contain_exactly("token-a", "token-b")
    end

    it "moves a token registered by a previous user to the current user" do
      previous_user = create(:user)
      create(:device, user: previous_user, token: "token-a", consumer_app: android_app, platform: "Android")

      post fcm_token_devices_path, params: params

      expect(previous_user.devices).to be_empty
      expect(user.devices.pluck(:token)).to eq(["token-a"])
    end

    it "creates the CareerPolitics app's row on first use" do
      post fcm_token_devices_path, params: { fcm_token: "token-a" }

      expect(response).to have_http_status(:ok)
      expect(ConsumerApp.find_by(app_bundle: "com.murari.careerpolitics", platform: :android)).to be_present
    end

    it "doesn't create other apps" do
      post fcm_token_devices_path, params: params.merge(app_bundle: "com.example.spam")

      expect(response).to have_http_status(:unprocessable_entity)
      expect(ConsumerApp.where(app_bundle: "com.example.spam")).to be_empty
    end

    it "refuses a request another site makes in the user's name" do
      post fcm_token_devices_path, params: params, headers: { "Origin" => "https://evil.example" }
      expect(response).to have_http_status(:forbidden)

      post fcm_token_devices_path, params: params, headers: { "Sec-Fetch-Site" => "cross-site" }
      expect(response).to have_http_status(:forbidden)

      expect(user.devices).to be_empty
    end

    it "accepts the app's own requests (no Origin, the app header)" do
      post fcm_token_devices_path, params: params, headers: { "X-CareerPolitics-App" => "1" }

      expect(response).to have_http_status(:ok)
    end

    it "returns a generic error without internal details on unexpected failures" do
      allow(ConsumerApp).to receive(:find_by).and_raise(StandardError, "secret internals")

      post fcm_token_devices_path, params: params

      expect(response).to have_http_status(:internal_server_error)
      expect(response.body).not_to include("secret internals")
    end
  end

  describe "DELETE /users/devices/fcm_token" do
    let(:android_app) { create(:consumer_app, platform: :android) }

    it "removes every device with that token, without a session" do
      create(:device, user: user, token: "token-a", consumer_app: android_app, platform: "Android")
      create(:device, token: "token-b", consumer_app: android_app, platform: "Android")
      sign_out user

      delete fcm_token_devices_path, params: { fcm_token: "token-a" }

      expect(response).to have_http_status(:no_content)
      expect(Device.pluck(:token)).to eq(["token-b"])
    end

    it "requires a token" do
      delete fcm_token_devices_path

      expect(response).to have_http_status(:bad_request)
    end

    it "leaves iOS devices alone" do
      ios_app = create(:consumer_app, platform: :ios)
      create(:device, user: user, token: "token-a", consumer_app: ios_app, platform: "iOS")

      delete fcm_token_devices_path, params: { fcm_token: "token-a" }

      expect(Device.pluck(:token)).to eq(["token-a"])
    end
  end

  describe "DELETE /users/devices/:id" do
    let(:device) { create(:device, user: user) }

    context "when device not found" do
      let(:incomplete_params) do
        {
          platform: device.platform,
          app_bundle: device.consumer_app.app_bundle
        }
      end

      it "returns an error" do
        delete device_path(123)

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body["error"]).to eq("Not Found")
        expect(response.parsed_body["status"]).to eq(404)
      end

      it "return an error if device id doesn't match params" do
        delete device_path(123), params: incomplete_params

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body["error"]).to eq("Not Found")
        expect(response.parsed_body["status"]).to eq(404)
      end
    end

    context "when device deleted" do
      let(:params) do
        {
          token: device.token,
          platform: device.platform,
          app_bundle: device.consumer_app.app_bundle
        }
      end

      it "deletes the device" do
        delete device_path(device.user.id), params: params

        expect(user.devices.count).to eq(0)
        expect(response).to have_http_status(:no_content)
        expect(Device.find_by(id: device.id)).to be_nil
      end
    end

    it "never deletes another user's device, whatever id is in the URL" do
      other_device = create(:device)

      delete device_path(other_device.user_id), params: {
        token: other_device.token, platform: other_device.platform, app_bundle: other_device.consumer_app.app_bundle
      }

      expect(response).to have_http_status(:not_found)
      expect(Device.find_by(id: other_device.id)).to be_present
    end
  end
end
