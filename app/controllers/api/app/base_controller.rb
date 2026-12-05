module Api
  module App
    # The Android app's own JSON for its native screens (the Jobs and Mock tests lists). Only for the app
    # (AppOnlyRequest: its header, never from another site; /api/app has no CORS), signed in with the WebView's
    # session cookie like the site's pages. Not the public API: no API keys, and its shape follows the app.
    #
    # [VERSION] is in every response; the app falls back to the web list for a version it doesn't know.
    class BaseController < ApplicationController
      include AppOnlyRequest

      VERSION = 1

      private

      # A conditional GET: true (and a 304 sent) when the app's copy, from [parts], is still current. Per person
      # (Cache-Control: private), and texts like "Closes in 3 days" or "Updated 2 hours ago" change with the hour.
      def unchanged_since_last_time?(*parts)
        !stale?(etag: [VERSION, current_user&.id, I18n.locale, ForemInstance.deployed_at, Time.current.beginning_of_hour,
                       *parts],
                public: false)
      end
    end
  end
end
