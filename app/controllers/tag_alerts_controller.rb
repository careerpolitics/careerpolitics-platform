# "Get alerts for #bpsc": follows the tag and turns that kind of push on, in one tap (the jobs list filtered by a tag,
# the job page, a mock test page). It's asked for right after someone shows interest, never on landing. Also used by
# the "Turn on" answer to the prompt shown after a follow. A form post, so it works without JavaScript; JSON for
# scripts. In the Android app, the page asks the app for the system notification permission afterwards.
class TagAlertsController < ApplicationController
  # Which push each kind turns on
  KINDS = {
    "jobs" => :mobile_job_notifications,
    "mock_tests" => :mobile_mock_exam_notifications
  }.freeze

  before_action :authenticate_user!

  def create
    column = KINDS[params[:kind].to_s]
    return head(:bad_request) unless column

    tag = Tag.find_by!(name: params[:tag].to_s.delete_prefix("#").strip.downcase)

    follow(tag)
    current_user.notification_setting.update!(column => true)

    respond_to do |format|
      format.html do
        # The Android app then asks for the notification permission (job_posts/_tag_alerts sends the bridge message)
        flash[:native_alert_permission] = { kind: params[:kind], tag: tag.name }.to_json
        redirect_back fallback_location: tag_path(tag.name),
                      notice: I18n.t("tag_alerts_controller.turned_on.#{params[:kind]}", tag: tag.name)
      end
      format.json { render json: { following: true, alerts: true, tag: tag.name } }
    end
  end

  private

  def follow(tag)
    return if current_user.following?(tag)

    current_user.follow(tag)
    # The followed-tags caches (FollowsController#clear_followed_tag_caches)
    Rails.cache.delete("#{current_user.cache_key}-#{current_user.formatted_last_followed_at}/followed_tags")
    Rails.cache.delete("#{current_user.cache_key_with_version}/user-info")
    Rails.cache.delete("#{current_user.cache_key_with_version}/user-info-json-#{RequestStore.store[:subforem_id]}")
  rescue ActiveRecord::RecordInvalid
    nil # followed a moment ago
  end
end
