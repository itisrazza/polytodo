# The three fields that a form has for when a to-do is due.
module DueFields
  private

  def due_from_fields
    @due_date, @due_time, @due_zone = params.expect(due: %i[date time zone]).values_at(:date, :time, :zone)
    if @due_date.blank?
      raise Due::Invalid if @due_time.present?
    elsif @due_time.blank?
      Due.new(date: @due_date)
    else
      time = @due_time.length == 5 ? "#{@due_time}:00" : @due_time
      Due.new(local: "#{@due_date}T#{time}", time_zone: @due_zone)
    end
  end

  def remember_due_fields(due)
    @due_date = due&.date&.iso8601 || due&.local&.strftime("%Y-%m-%d")
    @due_time = due&.local&.strftime(due.local.sec.zero? ? "%H:%M" : "%H:%M:%S")
    @due_zone = due&.time_zone || current_user.time_zone
  end
end
