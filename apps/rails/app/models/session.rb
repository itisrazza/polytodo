class Session < ApplicationRecord
  LIFETIME = 30.days

  belongs_to :user

  scope :active, -> { where(arel_table[:created_at].gt(LIFETIME.ago)) }
end
