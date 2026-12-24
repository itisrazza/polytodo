module ApplicationHelper
  def due_label(due, user = current_user)
    return due.date.strftime("%-d %b %Y") if due.date

    label = due.local.strftime("%-d %b %Y, %H:%M")
    due.time_zone == user.time_zone ? label : "#{label} (#{due.time_zone})"
  end

  def options_for_enum(values) = values.keys.map { |value| [ value.humanize, value ] }

  def recommendation_reason(reason, todo)
    case reason
    when "due_soon" then "Due #{due_label(todo.due)}"
    when "priority" then "#{todo.priority.humanize} priority"
    when "age" then "Waiting a while"
    else reason.humanize
    end
  end

  RECURRENCES = { "FREQ=DAILY" => "Every day", "FREQ=WEEKLY" => "Every week", "FREQ=MONTHLY" => "Every month",
                  "FREQ=YEARLY" => "Every year" }.freeze

  def recurrence_label(rule) = RECURRENCES.fetch(rule, "Custom")

  # The form offers the simple rules, and keeps any other that was set elsewhere.
  def recurrence_options(todo)
    options = RECURRENCES.map { |rule, label| [ label, rule ] }
    current = todo.recurrence_in_database
    current && !RECURRENCES.key?(current) ? options + [ [ "Custom (#{current})", current ] ] : options
  end

  def assignee_options(list) = list.members.order(:name).map { |member| [ member.name, member.id ] }

  def activity_sentence(activity, titles)
    subject = titles[activity.subject_id]
    verb = activity.action.split(".").last
    case activity.action
    when "member.added" then "joined"
    when "member.removed"
      activity.subject_id == activity.actor_id ? "left" : "removed #{subject || "a member"}"
    when "member.updated" then "changed the role of #{subject || "a member"}"
    when "todo.completed" then "completed an occurrence of “#{subject || "a to-do"}”"
    when "attachment.added" then "attached a file to “#{subject || "a to-do"}”"
    when "attachment.removed" then "deleted a file from “#{subject || "a to-do"}”"
    when /\Ainvitation/ then verb == "created" ? "sent an invitation" : "revoked an invitation"
    else
      changed = " (#{activity.fields.map { |field| field.delete_suffix("_id").humanize(capitalize: false) }.to_sentence})" if activity.fields.any?
      "#{verb} #{subject ? "“#{subject}”" : "a to-do that no longer exists"}#{changed}"
    end
  end

  def time_zones = TZInfo::Timezone.all_identifiers
end
