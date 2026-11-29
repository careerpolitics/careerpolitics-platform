namespace :consumer_apps do
  desc "Ensure the CareerPolitics Android ConsumerApp exists"
  # Runs from forem:setup (bin/setup and app_initializer:setup), so it must stay idempotent.
  # A failure is logged rather than raised so it never blocks a release.
  task ensure_android: :environment do
    ConsumerApp.find_or_create_by!(
      app_bundle: ConsumerApp::CAREERPOLITICS_ANDROID_BUNDLE,
      platform: "android",
      )
    Rails.logger.info("CareerPolitics Android consumer app initialized")
  rescue StandardError => e
    Rails.logger.error("Failed to initialize CareerPolitics consumer app: #{e.message}")
  end
end
