require "rails_helper"

RSpec.describe "Consumer apps tasks", type: :task do
  before do
    Rake.application["consumer_apps:ensure_android"].reenable
  end

  describe "consumer_apps:ensure_android" do
    it "creates the CareerPolitics Android consumer app" do
      expect { Rake::Task["consumer_apps:ensure_android"].invoke }.to change(ConsumerApp, :count).by(1)

      consumer_app = ConsumerApp.last
      expect(consumer_app.app_bundle).to eq(ConsumerApp::CAREERPOLITICS_ANDROID_BUNDLE)
      expect(consumer_app).to be_android
    end

    it "is idempotent" do
      Rake::Task["consumer_apps:ensure_android"].invoke
      Rake.application["consumer_apps:ensure_android"].reenable

      expect { Rake::Task["consumer_apps:ensure_android"].invoke }.not_to change(ConsumerApp, :count)
    end

    it "logs instead of raising so it never blocks a release" do
      allow(ConsumerApp).to receive(:find_or_create_by!).and_raise(ActiveRecord::ConnectionNotEstablished, "down")
      allow(Rails.logger).to receive(:error)

      expect { Rake::Task["consumer_apps:ensure_android"].invoke }.not_to raise_error
      expect(Rails.logger).to have_received(:error).with(/Failed to initialize CareerPolitics consumer app: down/)
    end
  end

  describe "forem:setup" do
    before do
      Rake.application["forem:setup"].reenable
      Rake.application["navigation_links:create"].reenable
    end

    it "ensures the CareerPolitics Android consumer app exists" do
      expect { Rake::Task["forem:setup"].invoke }
        .to change { ConsumerApp.exists?(app_bundle: ConsumerApp::CAREERPOLITICS_ANDROID_BUNDLE) }.from(false).to(true)
    end
  end
end
