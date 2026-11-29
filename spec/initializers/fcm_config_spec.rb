require "rails_helper"

RSpec.describe "FCM config initializer" do # rubocop:disable RSpec/DescribeClass
  let(:initializer_path) { Rails.root.join("config/initializers/fcm_config.rb") }

  it "does not touch the database on boot (safe during assets:precompile)" do
    allow(ConsumerApp).to receive(:find_or_create_by!)

    load initializer_path

    expect(ConsumerApp).not_to have_received(:find_or_create_by!)
  end
end
