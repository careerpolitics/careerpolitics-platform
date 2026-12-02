require "rails_helper"

RSpec.describe JobPosts::LifecycleWorker, type: :worker do
  it "moves job posts through their lifecycle" do
    allow(JobPost).to receive(:advance_lifecycle!)

    described_class.new.perform

    expect(JobPost).to have_received(:advance_lifecycle!)
  end
end
