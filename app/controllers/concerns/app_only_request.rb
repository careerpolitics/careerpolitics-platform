# Requests made by the Android app's own code (not its pages), signed in with the session cookie the app's WebView
# shares. The app can't send a CSRF token there, so instead every request must carry the X-CareerPolitics-App header:
# a page on another site can't add custom headers to a credentialed request without a CORS preflight, and this header
# is never allowed cross-origin. Requests that come with a foreign Origin are refused as well.
module AppOnlyRequest
  extend ActiveSupport::Concern

  APP_HEADER = "X-CareerPolitics-App".freeze

  included do
    skip_before_action :verify_authenticity_token
    before_action :require_app_request
  end

  private

  def require_app_request
    return if request.headers[APP_HEADER] == "1" && (request.origin.blank? || request.origin == URL.url.chomp("/"))

    render json: { error: "Not allowed" }, status: :forbidden
  end
end
