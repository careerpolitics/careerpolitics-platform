class MockExamAttemptPolicy < ApplicationPolicy
  # Tests a day for people without CP++ (nil = no limit). CP++ members are unlimited; resuming an attempt doesn't
  # count; results and solutions stay free.
  FREE_DAILY_ATTEMPTS = 2

  def create?
    require_user_in_good_standing!
    remaining = daily_attempts_remaining
    remaining.nil? || remaining.positive?
  end

  def show?
    record.user_id == user.id || user_any_admin?
  end

  def submit?
    record.user_id == user.id
  end

  def results?
    show?
  end

  # nil = unlimited
  def daily_attempts_remaining
    return if FREE_DAILY_ATTEMPTS.nil? || user.cached_base_subscriber?

    used = user.mock_exam_attempts.where(created_at: Time.current.beginning_of_day..).count
    [FREE_DAILY_ATTEMPTS - used, 0].max
  end

  class Scope < Scope
    def resolve
      if user.any_admin?
        scope.all
      else
        scope.where(user: user)
      end
    end
  end
end
