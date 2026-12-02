# frozen_string_literal: true

module PushNotifications
  module Payload
    # job_alert: a new job in a followed tag. job_update: a new stage of a saved job.
    class JobPostPayload < BasePayload
      attr_reader :job_post, :update

      def initialize(job_post:, update: nil)
        super(update ? :job_update : :job_alert)
        @job_post = job_post
        @update = update
      end

      def build
        base_payload(
          title: build_title,
          body: build_body,
          target: build_target(type: "JobPost", id: job_post.id, title: job_post.title, url: build_url(job_post.path)),
          action_context: { job_post_id: job_post.id, stage: update&.kind, category: job_post.category },
          # One notification per job: its next stage replaces the previous one
          group_key: "job_#{job_post.id}",
        )
      end

      private

      def build_title
        if update
          I18n.t("services.notifications.push_notifications.job.update_title", stage: update.display_title)
        else
          I18n.t("services.notifications.push_notifications.job.alert_title",
                 tag: job_post.tag&.name || job_post.category.to_s)
        end
      end

      def build_body
        details = []
        details << job_post.title
        if update&.event_date
          details << I18n.l(update.event_date, format: :long)
        elsif job_post.online_form? && job_post.deadline_at
          details << I18n.t("services.notifications.push_notifications.job.last_date",
                            date: I18n.l(job_post.deadline_at.to_date, format: :long))
        end
        details.join(" · ")
      end
    end
  end
end
