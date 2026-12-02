require "rails_helper"

RSpec.describe "AppNotificationActions" do
  let(:user) { create(:user) }
  let(:other) { create(:user) }
  let(:article) { create(:article, user: user) }
  let(:comment) { create(:comment, commentable: article, user: other) }
  let(:app_headers) { { "X-CareerPolitics-App" => "1" } }

  def act(params, headers: app_headers)
    post app_notification_actions_path, params: params, headers: headers
  end

  context "when signed in" do
    before { sign_in user }

    it "refuses requests without the app header" do
      act({ notification_action: "like", comment_id: comment.id }, headers: {})

      expect(response).to have_http_status(:forbidden)
      expect(Reaction.where(user: user, reactable: comment)).to be_empty
    end

    it "refuses requests from another site" do
      act({ notification_action: "like", comment_id: comment.id },
          headers: app_headers.merge("Origin" => "https://evil.example"))

      expect(response).to have_http_status(:forbidden)
    end

    it "replies to a comment" do
      expect do
        act({ notification_action: "reply", comment_id: comment.id, body: "Thanks, that helped!" })
      end.to change(Comment, :count).by(1)

      expect(response).to have_http_status(:created)
      reply = Comment.order(:id).last
      expect(reply.parent_id).to eq(comment.id)
      expect(reply.user_id).to eq(user.id)
      expect(reply.body_markdown).to eq("Thanks, that helped!")
    end

    it "comments on a post when there is no comment to reply to" do
      act({ notification_action: "reply", article_id: article.id, body: "Great post" })

      expect(response).to have_http_status(:created)
      expect(Comment.order(:id).last).to have_attributes(commentable_id: article.id, parent_id: nil)
    end

    it "likes a comment and never un-likes it" do
      2.times { act({ notification_action: "like", comment_id: comment.id }) }

      expect(response).to have_http_status(:ok)
      expect(Reaction.where(user: user, reactable: comment, category: "like").count).to eq(1)
    end

    it "follows back" do
      act({ notification_action: "follow_back", user_id: other.id })

      expect(response).to have_http_status(:ok)
      expect(user.following?(other)).to be(true)
    end

    it "marks the notifications about a comment as read" do
      notification = create(:notification, user: user, organization: nil, notifiable: comment)

      act({ notification_action: "mark_read", notifiable_type: "Comment", notifiable_id: comment.id })

      expect(response).to have_http_status(:ok)
      expect(notification.reload.read).to be(true)
    end

    it "rejects unknown actions" do
      act({ notification_action: "delete_everything" })

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  it "requires a signed-in user" do
    act({ notification_action: "like", comment_id: comment.id })

    expect(response).not_to have_http_status(:ok)
    expect(Reaction.where(reactable: comment)).to be_empty
  end
end
