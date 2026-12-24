# Gives each change to a list or to-do the next number in the list's sequence, and logs it.
# The version check, number and log entry share the save's transaction.
module Tracked
  extend ActiveSupport::Concern

  # Columns that aren't fields in their own right, and what to call those that are.
  FIELD_NAMES = { "due_on" => "due", "due_local" => "due", "due_zone" => "due" }.freeze
  UNLOGGED = %w[id list_id version change_seq purged_through due_at completed_at deleted_at created_at updated_at
                recurrence_anchor uid resource_name ical].freeze

  included do
    before_save :number_change, if: :has_changes_to_save?
    after_save :log_change, if: :saved_changes?
  end

  private

  def log_change
    Activity.record!(list_id: tracked_list_id, seq: @change_number || List.next_change!(id), subject_id: id, version:,
                     action: "#{model_name.element}.#{@logged_action || logged_action}", fields: logged_fields)
    @change_number = @logged_action = nil
  end

  def logged_action
    if previously_new_record? then "created"
    elsif saved_change_to_deleted_at? then deleted_at ? "deleted" : "restored"
    else "updated"
    end
  end

  def logged_fields
    return [] if previously_new_record?
    (saved_changes.keys - self.class::UNLOGGED).map { |column| FIELD_NAMES.fetch(column, column) }.uniq
  end
end
