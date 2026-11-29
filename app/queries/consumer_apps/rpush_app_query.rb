module ConsumerApps
  class RpushAppQuery
    def self.call(app_bundle:, platform:)
      new(app_bundle: app_bundle, platform: platform).call
    end

    def initialize(app_bundle:, platform:)
      @app_bundle = app_bundle
      @platform = platform
      @app_name = "#{app_bundle}.#{platform}"

      @consumer_app = ConsumerApps::FindOrCreateByQuery.call(
        app_bundle: @app_bundle,
        platform: @platform,
        )
    end

    def call
      if consumer_app.android?
        android_app = Rpush::Fcm::App.where(name: app_name).first
        android_app || recreate_android_app!
      elsif consumer_app.ios?
        ios_app = Rpush::Apns2::App.where(name: app_name).first
        ios_app || recreate_ios_app!
      end
    end

    private

    attr_reader :app_bundle, :app_name, :consumer_app, :platform

    def recreate_ios_app!
      # If the ConsumerApp doesn't have credentials there's no need to create it
      return if consumer_app.auth_credentials.blank?

      app = Rpush::Apns2::App.new
      app.name = app_name
      app.certificate = consumer_app.auth_credentials.to_s.gsub("\\n", "\n")
      app.environment = Rails.env
      app.password = ""
      app.bundle_id = app_bundle
      app.connections = 1
      app.save!
      app
    end

    # FCM HTTP v1 (Rpush >= 7) authenticates with a Firebase service account JSON;
    # legacy server keys stopped working when Google shut down the legacy API.
    def recreate_android_app!
      # If the ConsumerApp doesn't have credentials there's no need to create it
      return if consumer_app.auth_credentials.blank?

      json_key = consumer_app.auth_credentials.to_s
      project_id = firebase_project_id(json_key)
      if project_id.blank?
        Rails.logger.error("[Rpush] #{app_name}: credentials are not a Firebase service account JSON")
        return
      end

      app = Rpush::Fcm::App.new
      app.name = app_name
      app.json_key = json_key
      app.firebase_project_id = project_id
      app.connections = 1
      app.save!
      app
    end

    def firebase_project_id(json_key)
      parsed = JSON.parse(json_key)
      parsed["project_id"] if parsed.is_a?(Hash)
    rescue JSON::ParserError
      nil
    end
  end
end
