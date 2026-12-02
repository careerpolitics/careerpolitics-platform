class DevicesController < ApplicationController
  # Device's belongs_to :user association enforces that only authenticated
  # users are able to register devices. This replaces the Authenticated Users
  # Pusher Beams solution.
  # See: https://github.com/forem/forem/pull/12419/files#r563906038

  # Require authentication for all actions except unregistering by token (see below)
  before_action :authenticate_user!, except: %i[unregister_fcm_token]
  skip_before_action :verify_private_forem, only: %i[unregister_fcm_token]

  # Skip CSRF for API endpoints (mobile apps)
  skip_before_action :verify_authenticity_token, only: %i[create destroy fcm_token unregister_fcm_token]

  rescue_from ActiveRecord::ActiveRecordError, ArgumentError do |exc|
    Rails.logger.error "DevicesController Error: #{exc.class.name}: #{exc.message}"
    Rails.logger.error exc.backtrace
    render json: { error: "Couldn't register this device", status: 422 }, status: :unprocessable_entity
  end

  def create
    # Validate required parameters
    unless params[:token].present? && params[:platform].present? && params[:app_bundle].present?
      Rails.logger.warn "DevicesController#create - Missing required parameters"
      return render json: { error: "Missing required parameters", missing: %i[token platform app_bundle],
                            status: :bad_request },
                    status: :bad_request
    end

    consumer_app = ConsumerApp.find_or_create_by(
      app_bundle: params[:app_bundle],
      platform: params[:platform],
      )

    device = register_device(consumer_app: consumer_app, platform: params[:platform], token: params[:token])

    if device.errors.empty?
      Rails.logger.info "DevicesController#create - Device ##{device.id} registered for user ##{current_user.id}"
      render json: { id: device.id, status: :created }, status: :created
    else
      Rails.logger.error "DevicesController#create - Failed to persist device: " \
                           "#{device.errors.full_messages.join(', ')}"
      render json: { error: device.errors_as_sentence, status: :bad_request }, status: :bad_request
    end
  end

  def destroy
    device = Device.find_by(unauthenticated_params)


    unless device
      render json: { error: I18n.t("devices_controller.not_found"), status: 404 }, status: :not_found
      return
    end

    device.destroy

    if device.destroyed?
      head :no_content
    else
      render json: { error: device.errors_as_sentence, status: :bad_request }, status: :bad_request
    end
  end

  def fcm_token
    if params[:fcm_token].blank?
      return render json: { error: "FCM token is required" }, status: :bad_request
    end

    app_bundle = params[:app_bundle].presence || ConsumerApp::CAREERPOLITICS_ANDROID_BUNDLE
    platform_param = params[:platform].presence&.downcase || "android"

    # Map platform string to Device enum
    platform = case platform_param
               when "android" then "Android"
               when "ios" then "iOS"
               else "Android"
               end

    consumer_app = ConsumerApp.find_or_create_by(
      app_bundle: app_bundle,
      platform: platform
    )

    device = register_device(consumer_app: consumer_app, platform: platform, token: params[:fcm_token])

    if device.errors.empty?
      Rails.logger.info "DevicesController#fcm_token - Device ##{device.id} registered for user ##{current_user.id}"
      render json: { success: true, device_id: device.id }, status: :ok
    else
      Rails.logger.error "DevicesController#fcm_token - Failed to persist device: " \
                           "#{device.errors.full_messages.join(', ')}"
      render json: {
        error: "Failed to register device",
        details: device.errors.full_messages
      }, status: :unprocessable_entity
    end
  rescue StandardError => e
    Rails.logger.error "DevicesController#fcm_token - Unexpected error: #{e.class.name}: #{e.message}"
    Rails.logger.error e.backtrace
    render json: { error: "Internal server error" }, status: :internal_server_error
  end

  # DELETE /users/devices/fcm_token — called by the Android app when the user signs out.
  # Unauthenticated on purpose: by the time the app learns about the sign-out the web session
  # is already gone, and only the device itself (and FCM) knows its token.
  def unregister_fcm_token
    token = params[:fcm_token].presence || params[:token].presence
    return render json: { error: "FCM token is required" }, status: :bad_request if token.blank?

    # Android only: an unauthenticated caller must not be able to drop iOS registrations
    Device.android.where(token: token).delete_all
    head :no_content
  end

  private

  # One row per installed app (token), not per user: a user can have several devices, and a
  # token registered again under another account moves to that account instead of also
  # notifying the previous one.
  def register_device(consumer_app:, platform:, token:)
    device = nil

    # requires_new: a Rollback raised in a nested (non-savepoint) transaction would be swallowed
    # and leave the delete_all below committed
    Device.transaction(requires_new: true) do
      existing = Device.where(token: token, consumer_app: consumer_app, platform: platform)
      device = existing.find_by(user: current_user) || existing.first || existing.new
      existing.where.not(id: device.id).delete_all

      device.user = current_user
      raise ActiveRecord::Rollback unless device.save
    end

    device
  end

  def unauthenticated_params
    {
      user_id: params[:id],
      platform: params[:platform],
      token: params[:token],
      consumer_app: ConsumerApp.find_by(app_bundle: params[:app_bundle], platform: params[:platform]),
    }
  end
end
