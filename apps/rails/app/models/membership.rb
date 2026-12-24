class Membership < ApplicationRecord
  class OwnerCannotLeave < StandardError; end

  belongs_to :list
  belongs_to :user

  enum :role, { owner: "owner", editor: "editor", viewer: "viewer" }, validate: true

  def change_role!(role)
    transaction do
      errors.add(:role, :invalid) if owner? || role == "owner"
      raise ActiveRecord::RecordInvalid, self if errors.any?
      next if role == self.role
      update!(role:)
      list.log!("member.updated", user_id, fields: [ "role" ])
    end
  end

  # Their to-dos become unassigned, including any in the trash.
  def remove!
    raise OwnerCannotLeave if owner?
    transaction do
      list.log!("member.removed", user_id)
      list.todos.where(assignee_id: user_id).find_each { |todo| todo.update!(assignee_id: nil) }
      destroy!
    end
  end
end
