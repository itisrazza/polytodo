# An entry in a list's log. It also drives live updates: its number is the event ID.
class Activity < ApplicationRecord
  CHANNEL = "list_changes"
  NEWEST_FIRST = Keyset.new("activity", "activities.seq", type: "bigint", descending: true)

  belongs_to :list
  belongs_to :actor, class_name: "User"

  # Runs in the transaction of the change itself. Postgres holds the notification back
  # until that commits.
  def self.record!(list_id:, seq:, action:, subject_id:, version: nil, fields: [])
    create!(list_id:, seq:, action:, subject_id:, version:, fields:, actor: Current.user, source: Current.source)
    connection.exec_query("SELECT pg_notify($1, $2)::text", "Notify", [ CHANNEL, list_id ])
  end
end
