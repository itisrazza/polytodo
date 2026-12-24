module ApplicationHelper
  def due_label(due)
    return due.date.strftime("%-d %b %Y") if due.date

    label = due.local.strftime("%-d %b %Y, %H:%M")
    due.time_zone == current_user.time_zone ? label : "#{label} (#{due.time_zone})"
  end

  def options_for_enum(values) = values.keys.map { |value| [ value.humanize, value ] }
  def time_zones = TZInfo::Timezone.all_identifiers
end
