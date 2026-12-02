module IncomingWebhooks
  class RazorpayEventsController < ApplicationController
    skip_before_action :verify_authenticity_token

    def self.webhook_secret
      Settings::General.razorpay_webhook_secret
    end

    def create
      payload = request.body.read
      signature = request.headers["X-Razorpay-Signature"]

      unless signature.present? && verify_signature(payload, signature)
        head :bad_request and return
      end

      event = JSON.parse(payload)
      event_type = event["event"]

      Rails.logger.info "Razorpay webhook event: #{event_type}"

      case event_type
      when "payment.captured", "order.paid"
        handle_paid(event.dig("payload", "payment", "entity"))
      when "payment.failed"
        handle_failed(event.dig("payload", "payment", "entity"))
      when "refund.processed"
        handle_refund(event.dig("payload", "refund", "entity"))
      else
        Rails.logger.info "Unhandled Razorpay event type: #{event_type}"
      end

      head :ok
    end

    private

    def verify_signature(payload, signature)
      secret = self.class.webhook_secret
      return false if secret.blank?

      expected = OpenSSL::HMAC.hexdigest("SHA256", secret, payload)
      ActiveSupport::SecurityUtils.secure_compare(expected, signature)
    end

    # CP++ is given here too, so a payment counts even if the browser never came back to confirm
    def handle_paid(payment)
      return unless payment.is_a?(Hash) && payment["id"].present?

      Rails.logger.info "Razorpay payment captured: #{payment['id']}, amount: #{payment['amount']}"
      if payment["order_id"].present?
        result = Subscriptions::ActivateOrder.call(order_id: payment["order_id"], payment_id: payment["id"],
                                                   amount_paise: payment["amount"], method_type: payment["method"])
        Rails.logger.info "Razorpay order #{payment['order_id']}: #{result.status}"
      else
        CpPayment.find_by(razorpay_payment_id: payment["id"])&.update(amount_cents: payment["amount"],
                                                                      method_type: payment["method"])
      end
    end

    def handle_failed(payment)
      return unless payment.is_a?(Hash) && payment["id"].present?

      Rails.logger.info "Razorpay payment failed: #{payment['id']} (order #{payment['order_id']})"
      CpPayment.find_by(razorpay_payment_id: payment["id"])&.update(status: :failed)
    end

    # A full refund ends the subscription (and CP++, unless another one is current)
    def handle_refund(refund)
      return unless refund.is_a?(Hash) && refund["payment_id"].present?

      payment = CpPayment.find_by(razorpay_payment_id: refund["payment_id"])
      return unless payment

      payment.update(status: :refunded)
      return if refund["amount"].to_i < payment.amount_cents.to_i

      subscription = payment.cp_subscription
      subscription.update!(status: :cancelled, cancelled_at: Time.current) if subscription.active?
      Subscriptions::RevokeAccess.call(subscription.user, except: subscription)
    end
  end
end
