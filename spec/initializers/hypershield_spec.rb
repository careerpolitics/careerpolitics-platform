require "rails_helper"

RSpec.describe "Hypershield initializer" do # rubocop:disable RSpec/DescribeClass
  let(:initializer_path) { Rails.root.join("config/initializers/hypershield.rb") }
  let(:connection) { ActiveRecord::Base.connection }
  # The hypershield gem is only bundled in the :production group, so stand in for it here.
  let(:hypershield) do
    Module.new do
      class << self
        attr_accessor :enabled, :schemas, :log_sql
      end
    end
  end

  before do
    stub_const("Hypershield", hypershield)
    allow(Rails.env).to receive(:production?).and_return(true)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("ENV_AVAILABLE").and_return("true")
  end

  context "when ENABLE_HYPERSHIELD is not set" do
    before do
      allow(ENV).to receive(:[]).with("ENABLE_HYPERSHIELD").and_return(nil)
    end

    it "disables Hypershield without checking the database (safe during assets:precompile)" do
      allow(connection).to receive(:schema_exists?)

      load initializer_path

      expect(hypershield.enabled).to be(false)
      expect(connection).not_to have_received(:schema_exists?)
    end
  end

  context "when ENABLE_HYPERSHIELD is set" do
    before do
      allow(ENV).to receive(:[]).with("ENABLE_HYPERSHIELD").and_return("true")
    end

    it "configures the hypershield schema when it exists" do
      allow(connection).to receive(:schema_exists?).with("hypershield").and_return(true)

      load initializer_path

      expect(hypershield.enabled).to be(true)
      expect(hypershield.schemas[:hypershield][:hide]).to include("users.email", "encrypted_password")
      expect(hypershield.log_sql).to be(false)
    end

    it "logs instead of raising when the database is unreachable" do
      allow(connection).to receive(:schema_exists?).and_raise(ActiveRecord::ConnectionNotEstablished)
      allow(Rails.logger).to receive(:error)

      expect { load initializer_path }.not_to raise_error
      expect(Rails.logger).to have_received(:error).with(/ActiveRecord::ConnectionNotEstablished/)
    end
  end
end
