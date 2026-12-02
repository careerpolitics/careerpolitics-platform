FactoryBot.define do
  factory :job_post do
    association :user
    sequence(:title) { |n| "Government Job Update #{n}" }
    sequence(:slug) { |n| "government-job-update-#{n}" }
    post_type { "new_update" }
    link { "/the_cp_team/test-application" }
    status { "published" }
    published_at { Time.current }
    featured { false }
    position { 0 }

    trait :pending do
      status { "pending" }
      published_at { nil }
    end

    trait :online_form do
      post_type { "online_form" }
      deadline_at { 20.days.from_now }
    end
  end

  factory :saved_job do
    association :user
    association :job_post
  end

  factory :job_post_update do
    association :job_post
    kind { "admit_card" }
    event_date { 10.days.from_now.to_date }
    url { "https://example.gov.in/admit-card.pdf" }
  end
end
