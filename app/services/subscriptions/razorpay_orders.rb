module Subscriptions
  # The two Razorpay Orders API calls CP++ needs
  module RazorpayOrders
    API = "https://api.razorpay.com/v1/orders".freeze

    module_function

    # @return [Hash] the order (id, amount, currency, notes, status)
    def create(payload)
      response = HTTParty.post(API, basic_auth: auth, headers: { "Content-Type" => "application/json" },
                                    body: payload.to_json, timeout: 10)
      return response.parsed_response if response.success?

      raise Razorpay::Error, error_message(response.body)
    rescue JSON::ParserError => e
      raise Razorpay::Error, "Unable to parse Razorpay order response: #{e.message}"
    rescue HTTParty::Error, SocketError, Net::OpenTimeout, Net::ReadTimeout, Timeout::Error => e
      raise Razorpay::Error, "Unable to reach Razorpay orders API: #{e.message}"
    end

    # @return [Hash, nil] the order, or nil when it can't be read
    def fetch(order_id)
      response = HTTParty.get("#{API}/#{CGI.escape(order_id.to_s)}", basic_auth: auth, timeout: 10)
      response.success? ? response.parsed_response : nil
    rescue StandardError => e
      Rails.logger.error("[Razorpay] Order #{order_id} couldn't be read: #{e.class}")
      nil
    end

    def auth
      { username: Settings::General.razorpay_key_id, password: Settings::General.razorpay_key_secret }
    end

    def error_message(body)
      parsed = JSON.parse(body.to_s)
      return body unless parsed.is_a?(Hash)

      parsed.dig("error", "description") || parsed["error"] || body
    end
  end
end
