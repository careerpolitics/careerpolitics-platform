module JobPosts
  # Nightly: publishes scheduled posts, closes posts past their last date, archives long-closed ones
  # (JobPost.advance_lifecycle!). Hourly in config/schedule.yml so scheduled posts go live on time.
  class LifecycleWorker
    include Sidekiq::Job

    sidekiq_options queue: :low_priority, retry: 3, lock: :until_and_while_executing

    def perform
      JobPost.advance_lifecycle!
    end
  end
end
