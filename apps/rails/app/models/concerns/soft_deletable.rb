module SoftDeletable
  extend ActiveSupport::Concern

  RETENTION = 30.days

  included do
    scope :live, -> { where(deleted_at: nil) }
    # Items past their retention are never shown, even if nothing has purged them yet.
    scope :in_trash, -> { where(arel_table[:deleted_at].gt(RETENTION.ago)) }
    scope :retained, -> { live.or(in_trash) }
  end

  def soft_delete! = update!(deleted_at: Time.current)
  def restore! = update!(deleted_at: nil)
  def purge_at = deleted_at + RETENTION
end
