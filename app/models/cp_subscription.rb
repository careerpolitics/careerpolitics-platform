class CpSubscription < ApplicationRecord
  # One-time payments (Razorpay orders): each paid order gives this long
  PLANS = { "monthly" => 1.month, "yearly" => 12.months }.freeze
  # Renewing is allowed (and reminded) in the last days of a period; a renewal starts when the current one ends
  RENEWAL_WINDOW = 7.days
  REMINDER_BEFORE = 3.days

  # Kept when the user is deleted (invoice history): the user id is cleared
  belongs_to :user, optional: true
  has_many :cp_payments, dependent: :destroy

  # pending = order created, not paid yet (plan and amount fixed here, never taken from the browser at confirm)
  enum :status, { trial: 0, active: 1, halted: 2, cancelled: 3, expired: 4, pending: 5 }

  validates :provider, presence: true
  validates :status, presence: true
  validates :razorpay_order_id, uniqueness: true, allow_nil: true

  scope :current, -> { where(status: %i[trial active]) }
  scope :trials_expiring_before, ->(time) { trial.where("trial_ends_at <= ?", time) }
  scope :lapsed, -> { active.where(current_period_end: ..Time.current) }

  def self.plan_for(value)
    PLANS.key?(value.to_s) ? value.to_s : "monthly"
  end

  def self.amount_for(plan)
    plan == "yearly" ? Settings::General.razorpay_yearly_amount_paise : Settings::General.razorpay_monthly_amount_paise
  end

  def self.plan_length(plan)
    PLANS.fetch(plan_for(plan))
  end

  def trial_expired?
    trial? && trial_ends_at.present? && trial_ends_at <= Time.current
  end

  def display_status
    return "Trial (expires #{trial_ends_at.strftime('%B %d, %Y')})" if trial? && trial_ends_at.present?

    status.humanize
  end
end
