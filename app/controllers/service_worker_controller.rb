class ServiceWorkerController < ApplicationController
  ANDROID_APP_ID = ConsumerApp::CAREERPOLITICS_ANDROID_BUNDLE
  GOOGLE_PLAY_URL = "https://play.google.com/store/apps/details?id=#{ANDROID_APP_ID}".freeze

  skip_before_action :verify_authenticity_token
  before_action :set_cache_control_headers, only: %i[index manifest]

  def index
    set_surrogate_key_header "serviceworker-js"
    render formats: [:js]
  end

  # GET /manifest: the web app manifest (name, icons, colours). It names the Android app as the related app and
  # prefers it, so Chrome on Android offers to install the app from Google Play rather than the website.
  def manifest
    set_surrogate_key_header "web-app-manifest"
    render json: manifest_json, content_type: "application/manifest+json"
  end

  private

  def manifest_json
    name = Settings::Community.community_name
    {
      name: name,
      short_name: name,
      description: Settings::Community.community_description.presence,
      start_url: "/",
      scope: "/",
      display: "browser",
      background_color: "#ffffff",
      theme_color: "#ffffff",
      icons: [192, 512].map do |size|
        { src: helpers.optimized_image_url(Settings::General.logo_png, width: size, fetch_format: "png"),
          sizes: "#{size}x#{size}", type: "image/png" }
      end,
      related_applications: [{ platform: "play", url: GOOGLE_PLAY_URL, id: ANDROID_APP_ID }],
      prefer_related_applications: true
    }.compact
  end
end
