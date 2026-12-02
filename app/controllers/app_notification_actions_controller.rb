# Actions from the Android app's push notifications: reply to a comment, like it, follow back, mark as read.
#
# Signed in with the session cookie the app's WebView shares. The app can't send a CSRF token from a
# notification, so instead every request must carry the X-CareerPolitics-App header: a page on another site
# can't add custom headers to a credentialed request without a CORS preflight, and this header is never
# allowed cross-origin. Requests that come with a foreign Origin are refused as well.
class AppNotificationActionsController < ApplicationController
  APP_HEADER = "X-CareerPolitics-App".freeze

  skip_before_action :verify_authenticity_token
  before_action :require_app_request
  before_action :authenticate_user!

  def create
    case params[:notification_action]
    when "reply" then reply
    when "like" then like
    when "follow_back" then follow_back
    when "mark_read" then mark_read
    else
      skip_authorization
      render json: { error: "Unknown action" }, status: :unprocessable_entity
    end
  end

  private

  def require_app_request
    return if request.headers[APP_HEADER] == "1" && (request.origin.blank? || request.origin == URL.url.chomp("/"))

    render json: { error: "Not allowed" }, status: :forbidden
  end

  # body + comment_id (reply to that comment) or article_id (comment on the post)
  def reply
    parent = Comment.find(params[:comment_id]) if params[:comment_id].present?
    commentable = parent ? parent.commentable : Article.published.find(params.require(:article_id))
    rate_limit!(current_user.decorate.considered_new? ? :comment_antispam_creation : :comment_creation)

    comment = CommentCreator.build_comment(
      {
        body_markdown: params.require(:body),
        commentable_id: commentable.id,
        commentable_type: commentable.class.name,
        parent_id: parent&.id
      },
      current_user: current_user,
    )
    authorize comment
    if blocked?(commentable, parent)
      render json: { error: I18n.t("comments_controller.moderated") }, status: :unprocessable_entity
    elsif comment.save && comment.persisted?
      mark_notifications_read(parent || commentable)
      render json: { id: comment.id, path: comment.path }, status: :created
    else
      render json: { error: comment.errors_as_sentence }, status: :unprocessable_entity
    end
  end

  # comment_id: like that comment (never un-likes, unlike the site's toggle)
  def like
    comment = Comment.find(params.require(:comment_id))
    skip_authorization # like ReactionsController: any signed-in user may react
    result = ReactionHandler.create(
      { reactable_type: "Comment", reactable_id: comment.id, category: "like" },
      current_user: current_user,
    )
    if result.success?
      render json: { result: "liked" }
    else
      render json: { error: result.errors_as_sentence }, status: :unprocessable_entity
    end
  end

  # user_id: follow the user who just followed you
  def follow_back
    user = User.find(params.require(:user_id))
    authorize Follow, :create?
    if current_user.rate_limiter.limit_by_action("follow_account")
      render json: { error: I18n.t("follows_controller.daily_limit") }, status: :too_many_requests
      return
    end

    follow = current_user.follow(user)
    Notification.send_new_follower_notification(follow) if Follow.need_new_follower_notification_for?("User")
    render json: { result: "followed" }
  rescue ActiveRecord::RecordInvalid
    render json: { result: "followed" } # already following
  end

  # notifiable_type + notifiable_id: the comment / post the notification was about
  def mark_read
    skip_authorization
    type = params.require(:notifiable_type).to_s
    unless %w[Comment Article].include?(type)
      render json: { error: "Unsupported notification" }, status: :unprocessable_entity
      return
    end

    mark_notifications_read(type.constantize.find(params.require(:notifiable_id)))
    render json: { result: "read" }
  end

  # The notifications about [notifiable]: comments, reactions and mentions of it
  def mark_notifications_read(notifiable)
    unread = current_user.notifications.unread
    mention_ids = Mention.where(user_id: current_user.id, mentionable: notifiable).ids
    unread.where(notifiable: notifiable)
      .or(unread.where(notifiable_type: "Mention", notifiable_id: mention_ids))
      .update_all(read: true, read_at: Time.current)
    current_user.touch(:last_notification_activity)
  end

  # Same rules as CommentsController#user_blocked?
  def blocked?(commentable, parent)
    return false if current_user.blocked_by_count.zero?
    return true if UserBlock.blocking?(commentable.user_id, current_user.id)
    return false unless parent

    thread_author_ids = [parent.user_id] + parent.ancestors.pluck(:user_id)
    UserBlock.exists?(blocker_id: thread_author_ids, blocked_id: current_user.id)
  end
end
