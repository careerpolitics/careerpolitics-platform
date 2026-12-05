module Payments
  # The Google Play Developer API, for CP++ bought in the Android app (one-time products).
  #
  # Signs in as a service account (GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: the key file's JSON; the account needs
  # "View financial data" and "Manage orders and subscriptions" in Play Console). Purchases are always read from
  # Google, never taken from the app or a notification.
  module GooglePlay
    API_URL = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications".freeze
    TOKEN_URL = "https://oauth2.googleapis.com/token".freeze
    SCOPE = "https://www.googleapis.com/auth/androidpublisher".freeze
    ACCESS_TOKEN_CACHE_KEY = "google_play_access_token".freeze
    TIMEOUT = 10

    # purchaseState / consumptionState of a product purchase
    PURCHASED = 0
    CANCELLED = 1
    PENDING = 2
    NOT_CONSUMED = 0

    # Google couldn't be asked (network, credentials, 5xx): worth retrying, unlike an unknown purchase
    Error = Class.new(StandardError)

    module_function

    def configured?
      credentials.present?
    end

    def package_name
      ApplicationConfig["GOOGLE_PLAY_PACKAGE_NAME"].presence || ConsumerApp::CAREERPOLITICS_ANDROID_BUNDLE
    end

    # The purchase as Google has it (purchaseState, consumptionState, orderId, purchaseTimeMillis,
    # obfuscatedExternalAccountId, purchaseType, …), or nil if there's no such purchase
    def product_purchase(product_id, purchase_token)
      request(:get, purchase_url(product_id, purchase_token))
    end

    # Lets the person buy the product again (the next period). Also counts as acknowledging it: Google refunds
    # purchases that are neither acknowledged nor consumed within 3 days.
    def consume(product_id, purchase_token)
      request(:post, "#{purchase_url(product_id, purchase_token)}:consume")
    end

    # Sent with the purchase (BillingFlowParams#setObfuscatedAccountId), so a purchase can be matched to its account
    # even when the app never reported it: the user id plus a signature, so it can't be made up for another account.
    # No personal data; at most 64 characters (Play's limit).
    def account_id(user)
      "#{user.id}.#{account_signature(user.id)}"
    end

    def user_for_account_id(value)
      id, signature = value.to_s.split(".", 2)
      return if id.blank? || signature.blank?

      expected = account_signature(id)
      return unless signature.bytesize == expected.bytesize && ActiveSupport::SecurityUtils.secure_compare(signature, expected)

      User.find_by(id: id)
    end

    def account_signature(user_id)
      OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "google_play_account:#{user_id}")[0, 32]
    end

    def purchase_url(product_id, purchase_token)
      "#{API_URL}/#{ERB::Util.url_encode(package_name)}/purchases/products/#{ERB::Util.url_encode(product_id)}" \
        "/tokens/#{ERB::Util.url_encode(purchase_token)}"
    end

    # The parsed JSON (an empty hash for an empty body), nil for an unknown or invalid purchase
    def request(method, url)
      response = HTTParty.public_send(method, url, headers: { "Authorization" => "Bearer #{access_token}" },
                                                   timeout: TIMEOUT)
      case response.code
      when 200..299 then response.body.present? ? JSON.parse(response.body) : {}
      when 400, 404, 410 then nil
      else
        Rails.cache.delete(ACCESS_TOKEN_CACHE_KEY) if response.code == 401
        raise Error, "Google Play API: HTTP #{response.code}"
      end
    rescue HTTParty::Error, SocketError, Timeout::Error, Errno::ECONNREFUSED, Errno::ECONNRESET, JSON::ParserError => e
      raise Error, "Google Play API: #{e.class.name}"
    end

    # OAuth token for the service account (JWT bearer grant), kept until shortly before it expires
    def access_token
      cached = Rails.cache.read(ACCESS_TOKEN_CACHE_KEY)
      return cached if cached.present?

      raise Error, "Google Play isn't configured (GOOGLE_PLAY_SERVICE_ACCOUNT_JSON)" unless configured?

      response = HTTParty.post(TOKEN_URL, body: { grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
                                                  assertion: signed_assertion },
                                          timeout: TIMEOUT)
      raise Error, "Google sign-in for Play failed: HTTP #{response.code}" unless response.code == 200

      body = JSON.parse(response.body)
      expires_in = body["expires_in"].to_i
      Rails.cache.write(ACCESS_TOKEN_CACHE_KEY, body["access_token"], expires_in: [expires_in - 300, 60].max)
      body["access_token"]
    rescue HTTParty::Error, SocketError, Timeout::Error, Errno::ECONNREFUSED, Errno::ECONNRESET, JSON::ParserError => e
      raise Error, "Google sign-in for Play failed: #{e.class.name}"
    end

    def signed_assertion
      now = Time.current.to_i
      claims = { iss: credentials["client_email"], scope: SCOPE, aud: TOKEN_URL, iat: now, exp: now + 3600 }
      JWT.encode(claims, OpenSSL::PKey::RSA.new(credentials["private_key"]), "RS256")
    end

    def credentials
      json = ApplicationConfig["GOOGLE_PLAY_SERVICE_ACCOUNT_JSON"]
      return if json.blank?

      parsed = JSON.parse(json)
      parsed if parsed["client_email"].present? && parsed["private_key"].present?
    rescue JSON::ParserError
      nil
    end
  end
end
