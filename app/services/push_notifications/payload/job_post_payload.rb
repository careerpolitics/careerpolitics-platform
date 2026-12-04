# frozen_string_literal: true

module PushNotifications
  module Payload
    # job_alert: a new job in a followed tag (JobPosts::NotifyFollowersWorker).
    # job_update: a stage the team announced to the tag's followers (JobPosts::AnnounceStageWorker): a new stage, or
    # a changed date ("Prelims exam: date changed · 10 Sep → 28 Sep") or one now to be announced.
    class JobPostPayload < BasePayload
      attr_reader :job_post, :update, :previous_date

      def initialize(job_post:, update: nil, previous_date: nil)
        super(update ? :job_update : :job_alert)
        @job_post = job_post
        @update = update
        @previous_date = previous_date
      end

      def build
        base_payload(
          title: build_title,
          body: build_body,
          target: build_target(type: "JobPost", id: job_post.id, title: job_post.title, url: build_url(target_path)),
          action_context: { job_post_id: job_post.id, stage: update&.kind, tags: job_post.tag_names },
          # One notification per job: its next stage replaces the previous one
          group_key: "job_#{job_post.id}",
        )
      end

      private

      def i18n_scope
        "services.notifications.push_notifications.job"
      end

      # A stage push opens the job page at that stage
      def target_path
        update ? "#{job_post.path}#stage-#{update.id}" : job_post.path
      end

      def build_title
        return I18n.t("alert_title", scope: i18n_scope, tag: job_post.primary_tag_name.to_s) unless update
        return I18n.t("date_tba_title", scope: i18n_scope, stage: update.display_title) if previous_date && !update.event_date
        return I18n.t("date_changed_title", scope: i18n_scope, stage: update.display_title) if previous_date

        I18n.t("update_title", scope: i18n_scope, stage: update.display_title)
      end

      def build_body
        details = [job_post.title]
        if update && previous_date && update.event_date
          details << I18n.t("date_change", scope: i18n_scope, from: long_date(previous_date), to: long_date(update.event_date))
        elsif update && previous_date
          details << I18n.t("was_date", scope: i18n_scope, date: long_date(previous_date))
        elsif update&.event_date
          details << long_date(update.event_date)
        elsif !update && job_post.online_form? && job_post.deadline_at
          details << I18n.t("last_date", scope: i18n_scope, date: long_date(job_post.deadline_at.to_date))
        end
        details.join(" · ")
      end

      def long_date(date)
        I18n.l(date, format: :long)
      end
    end
  end
end
