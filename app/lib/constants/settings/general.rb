module Constants
  module Settings
    module General
      IMAGE_PLACEHOLDER = "https://url/image.png".freeze

      def self.details
        {
          ahoy_tracking: {
            description: I18n.t("lib.constants.settings.general.ahoy_tracking.description")
          },
          customerio_cdp_enabled: {
            description: I18n.t("lib.constants.settings.general.customerio_cdp_enabled.description")
          },
          billboard_enabled_countries: {
            description: I18n.t("lib.constants.settings.general.billboard_enabled_countries.description")
          },
          contact_email: {
            description: I18n.t("lib.constants.settings.general.contact_email.description"),
            placeholder: "hello@example.com"
          },
          credit_prices_in_cents: {
            small: {
              description: I18n.t("lib.constants.settings.general.credit.small.description"),
              placeholder: ""
            },
            medium: {
              description: I18n.t("lib.constants.settings.general.credit.medium.description"),
              placeholder: ""
            },
            large: {
              description: I18n.t("lib.constants.settings.general.credit.large.description"),
              placeholder: ""
            },
            xlarge: {
              description: I18n.t("lib.constants.settings.general.credit.xlarge.description"),
              placeholder: ""
            }
          },
          favicon_url: {
            description: I18n.t("lib.constants.settings.general.favicon.description"),
            placeholder: IMAGE_PLACEHOLDER
          },
          ga_tracking_id: {
            description: I18n.t("lib.constants.settings.general.ga_tracking.description"),
            placeholder: ""
          },
          ga_analytics_4_id: {
            description: I18n.t("lib.constants.settings.general.ga_analytics_4.description"),
            placeholder: ""
          },
          cookie_banner_user_context: {
            description: I18n.t("lib.constants.settings.general.cookie_banner_user_context.description"),
            placeholder: "off"
          },
          coolie_banner_platform_context: {
            description: I18n.t("lib.constants.settings.general.coolie_banner_platform_context.description"),
            placeholder: "off"
          },
          health_check_token: {
            description: I18n.t("lib.constants.settings.general.health.description"),
            placeholder: I18n.t("lib.constants.settings.general.health.placeholder")
          },
          logo_png: {
            description: I18n.t("lib.constants.settings.general.logo_png.description"),
            placeholder: IMAGE_PLACEHOLDER
          },
          logo_svg: {
            description: I18n.t("lib.constants.settings.general.logo_svg.description"),
            placeholder: IMAGE_PLACEHOLDER
          },
          main_social_image: {
            description: I18n.t("lib.constants.settings.general.main_social.description"),
            placeholder: IMAGE_PLACEHOLDER
          },
          mailchimp_api_key: {
            description: I18n.t("lib.constants.settings.general.mailchimp_api.description"),
            placeholder: ""
          },
          mailchimp_newsletter_id: {
            description: I18n.t("lib.constants.settings.general.mailchimp_news.description"),
            placeholder: ""
          },
          mailchimp_tag_moderators_id: {
            description: I18n.t("lib.constants.settings.general.mailchimp_tag_mod.description"),
            placeholder: ""
          },
          mailchimp_community_moderators_id: {
            description: I18n.t("lib.constants.settings.general.mailchimp_mod.description"),
            placeholder: ""
          },
          mascot_image_url: {
            description: I18n.t("lib.constants.settings.general.mascot_image.description"),
            placeholder: IMAGE_PLACEHOLDER
          },
          mascot_user_id: {
            description: I18n.t("lib.constants.settings.general.mascot_user.description"),
            placeholder: "1"
          },
          meta_keywords: {
            description: "",
            placeholder: I18n.t("lib.constants.settings.general.meta_keywords.description")
          },
          onboarding_newsletter_content: {
            description: I18n.t("lib.constants.settings.general.onboarding_newsletter_content.description"),
            placeholder: I18n.t("lib.constants.settings.general.onboarding_newsletter_content.placeholder")
          },
          onboarding_newsletter_opt_in_head: {
            description: I18n.t("lib.constants.settings.general.onboarding_newsletter_opt_in_head.description"),
            placeholder: I18n.t("lib.constants.settings.general.onboarding_newsletter_opt_in_head.placeholder")
          },
          onboarding_newsletter_opt_in_subhead: {
            description: I18n.t("lib.constants.settings.general.onboarding_newsletter_opt_in_subhead.description"),
            placeholder: I18n.t("lib.constants.settings.general.onboarding_newsletter_opt_in_subhead.placeholder")
          },
          geos_with_allowed_default_email_opt_in: {
            description: I18n.t("lib.constants.settings.general.geos_with_allowed_default_email_opt_in.description"),
            placeholder: I18n.t("lib.constants.settings.general.geos_with_allowed_default_email_opt_in.placeholder")
          },
          geos_with_allowed_anonymous_tracking: {
            description: I18n.t("lib.constants.settings.general.geos_with_allowed_anonymous_tracking.description"),
            placeholder: I18n.t("lib.constants.settings.general.geos_with_allowed_anonymous_tracking.placeholder")
          },
          push_job_digest_hour_utc: {
            description: "Hour (UTC) of the daily job alert digest and the deadline reminders, sent at half past (2 = 8 am IST)",
            placeholder: 2
          },
          push_job_alert_daily_limit: {
            description: "Instant job alerts per person per day (people who chose \"Right away\")",
            placeholder: 3
          },
          push_job_deadline_reminder_days: {
            description: "Days before a saved job's last date to remind, comma-separated",
            placeholder: "3,1"
          },
          push_followed_posts_daily_limit: {
            description: "Pushes for new posts from followed people and tags, per person per day (opt-in)",
            placeholder: 3
          },
          push_weekly_digest_wday: {
            description: "Day of the weekly digest push (0 = Sunday … 6 = Saturday)",
            placeholder: 0
          },
          push_weekly_digest_hour_utc: {
            description: "Hour (UTC) of the weekly digest push, sent at half past (4 = 10 am IST)",
            placeholder: 4
          },
          periodic_email_digest: {
            description: I18n.t("lib.constants.settings.general.periodic.description"),
            placeholder: 2
          },
          sidebar_tags: {
            description: I18n.t("lib.constants.settings.general.sidebar.description"),
            placeholder: I18n.t("lib.constants.settings.general.sidebar.placeholder")
          },
          razorpay_key_id: {
            description: I18n.t("lib.constants.settings.general.razorpay_key_id.description",
                                default: "Razorpay Key ID for payment processing"),
            placeholder: "rzp_live_...."
          },
          razorpay_key_secret: {
            description: I18n.t("lib.constants.settings.general.razorpay_key_secret.description",
                                default: "Razorpay Key Secret for payment processing"),
            placeholder: "your_razorpay_secret"
          },
          razorpay_webhook_secret: {
            description: I18n.t("lib.constants.settings.general.razorpay_webhook_secret.description",
                                default: "Razorpay Webhook Secret for verifying webhook signatures"),
            placeholder: "your_razorpay_webhook_secret"
          },
          razorpay_monthly_amount_paise: {
            description: I18n.t("lib.constants.settings.general.razorpay_monthly_amount_paise.description",
                                default: "Monthly plan amount in paise (e.g. 9900 = ₹99). Used for Razorpay order creation."),
            placeholder: "9900"
          },
          razorpay_yearly_amount_paise: {
            description: I18n.t("lib.constants.settings.general.razorpay_yearly_amount_paise.description",
                                default: "Yearly plan amount in paise (e.g. 99900 = ₹999). Used for Razorpay order creation."),
            placeholder: "99900"
          },
          suggested_tags: {
            description: I18n.t("lib.constants.settings.general.tags.description"),
            placeholder: I18n.t("lib.constants.settings.general.tags.placeholder")
          },
          twitter_hashtag: {
            description: I18n.t("lib.constants.settings.general.hashtag.description"),
            placeholder: I18n.t("lib.constants.settings.general.hashtag.placeholder")
          },
          video_encoder_key: {
            description: I18n.t("lib.constants.settings.general.video.description"),
            placeholder: ""
          },
          display_sidebar_onboarding_checklist: {
            description: I18n.t("lib.constants.settings.general.display_sidebar_onboarding_checklist.description")
          },
          enable_agent_sessions: {
            description: I18n.t("lib.constants.settings.general.enable_agent_sessions.description",
                                default: "Enable the Agent Sessions feature for uploading and embedding coding agent session transcripts.")
          },
          enable_ai_disclosure: {
            description: I18n.t("lib.constants.settings.general.enable_ai_disclosure.description",
                                default: "Allow authors to disclose AI tooling usage when publishing or editing posts.")
          },
          limit_post_creation_to_admins: {
            description: I18n.t("lib.constants.settings.general.limit_post_creation_to_admins.description")
          },
          appeal_auto_unflag_threshold: {
            description: I18n.t("lib.constants.settings.general.appeal_auto_unflag_threshold.description"),
            placeholder: 1.01
          }
        }
      end
    end
  end
end
