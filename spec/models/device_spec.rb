require "rails_helper"

RSpec.describe Device do
  let(:device) { create(:device) }
  let(:user) { create(:user) }

  describe "validations" do
    subject { device }

    describe "builtin validations" do
      it { is_expected.to belong_to(:consumer_app) }
      it { is_expected.to belong_to(:user) }

      it { is_expected.to validate_presence_of(:token) }
      it { is_expected.to validate_uniqueness_of(:token).scoped_to(%i[user_id platform consumer_app_id]) }
    end
  end

  describe "#create_notification" do
    let(:data_hash) { { "alert" => "Hello World" } }

    context "when iOS device" do
      let(:consumer_app_ios) { create(:consumer_app, platform: :ios) }

      it "creates an Apns2 notification" do
        mocked_objects = mock_rpush(consumer_app_ios)

        device = create(:device, user: user, platform: "iOS")
        device.create_notification("Subtitle", "Body", data_hash)
        expect(mocked_objects[:rpush_notification].data[:aps][:alert][:title]).to eq(Settings::Community.community_name)
        expect(mocked_objects[:rpush_notification].data[:aps][:alert][:subtitle]).to eq("Subtitle")
        expect(mocked_objects[:rpush_notification].data[:aps][:alert][:body]).to eq("Body")
        expect(mocked_objects[:rpush_notification].data[:aps][:"thread-id"]).to eq(Settings::Community.community_name)
        expect(mocked_objects[:rpush_notification].data[:aps][:sound]).to eq("default")
        expect(mocked_objects[:rpush_notification].data[:aps][:"mutable-content"]).to eq(1)
        expect(mocked_objects[:rpush_notification].data[:data]).to eq(data_hash)
      end
    end

    context "when Android device" do
      let(:consumer_app_android) { create(:consumer_app, platform: :android) }
      let(:payload) do
        {
          notification_type: "comment_reply",
          channel: "comment_replies",
          url: "https://example.com/post/1",
          actor: { id: 7, username: "ana" }.to_json,
          count: 3
        }
      end

      it "creates a data-only FCM notification with a flat map of strings" do
        mocked_objects = mock_rpush(consumer_app_android)

        device = create(:device, user: user, platform: "Android", consumer_app: consumer_app_android)
        device.create_notification("Title", "Body", payload)

        notification = mocked_objects[:rpush_notification]
        expect(notification.device_token).to eq(device.token)
        expect(notification.notification).to be_nil
        expect(notification.data).to eq(
                                       "notification_type" => "comment_reply",
                                       "channel" => "comment_replies",
                                       "url" => "https://example.com/post/1",
                                       "actor" => { id: 7, username: "ana" }.to_json,
                                       "count" => "3",
                                       "title" => "Title",
                                       "body" => "Body",
                                       "recipient_id" => user.id.to_s,
                                       )
      end
    end
  end
end
