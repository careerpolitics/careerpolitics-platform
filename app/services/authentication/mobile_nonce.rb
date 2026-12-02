module Authentication
  # Nonces for the Android app's Google sign-in: the app asks for one, Google puts it in the ID token, and
  # mobile_exchange accepts it once. A leaked ID token can't be replayed.
  module MobileNonce
    LIFETIME = 10.minutes

    module_function

    def issue
      verifier.generate(SecureRandom.hex(16), expires_in: LIFETIME)
    end

    # true when [nonce] was issued here, is still valid and hasn't been used before (it's used up now)
    def consume(nonce)
      return false if nonce.blank? || !verifier.valid_message?(nonce)

      Rails.cache.write("mobile_auth_nonce/#{Digest::SHA256.hexdigest(nonce)}", 1, expires_in: LIFETIME,
                                                                                    unless_exist: true)
    end

    def verifier
      Rails.application.message_verifier(:mobile_auth_nonce)
    end
  end
end
