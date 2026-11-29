# Firebase Cloud Messaging (FCM) configuration
# Ensures FCM is properly configured for push notifications
#
# The CareerPolitics Android ConsumerApp record is created by `rake consumer_apps:ensure_android`
# (run from `forem:setup` during release), not here: initializers also run during
# `assets:precompile`, where the database may be unreachable.

Rails.application.config.after_initialize do
  fcm_configured =
    ApplicationConfig['RPUSH_FCM_JSON'].present? ||
    ApplicationConfig['RPUSH_FCM_KEY'].present?

  if fcm_configured
    Rails.logger.info(
      "FCM is configured for Android push notifications"
    )
  else
    Rails.logger.warn(
      "FCM is not configured. Set RPUSH_FCM_JSON (Firebase service account JSON)"
    )
  end
end
