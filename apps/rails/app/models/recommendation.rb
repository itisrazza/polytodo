# The to-dos suggested to a user for one day, by the rules in spec/jobs.md.
class Recommendation < ApplicationRecord
  LIMIT = 5
  READY_AT = 5 # o'clock, in the user's zone
  RETENTION = 30.days

  Item = Data.define(:todo, :score, :reasons)

  belongs_to :user

  class << self
    # Today's, made now if they haven't been. Several requests may do that at once; the
    # first to finish wins.
    def today(user)
      find_by(user:, date: user.today) || generate(user)
    end

    def generate(user)
      items = pick(user).map { |item| { todo_id: item.todo.id, score: item.score, reasons: item.reasons } }
      recommendation = new(user:, date: user.today, items:)
      # Someone with nothing to do yet gets another chance later in the day.
      return recommendation if items.empty?

      insert({ id: SecureRandom.uuid_v7, user_id: user.id, date: recommendation.date, items:, created_at: Time.current },
             unique_by: [ :user_id, :date ], record_timestamps: false)
      find_by!(user:, date: recommendation.date)
    end

    private

    def pick(user)
      today = user.today
      scored = candidates(user).filter_map { |todo| score(todo, user, today) }
      scored.min_by(LIMIT) { |item| rank(item) }
    end

    def candidates(user)
      Todo.live.where(status: %i[open in_progress]).where(list_id: user.lists.live.select(:id))
          .merge(Todo.where(assignee: user).or(Todo.where(assignee: nil, list_id: user.lists_that_allow(:manage).select(:id))))
          .select(:id, :title, :status, :priority, :due_on, :due_local, :due_zone, :created_at)
    end

    def score(todo, user, today)
      points = { **deadline(todo, user, today), "priority" => { "high" => 30, "medium" => 15, "low" => 5 }.fetch(todo.priority, 0),
                 "age" => ((today - todo.created_at.in_time_zone(user.time_zone).to_date).to_i / 7).clamp(0, 10),
                 "in_progress" => todo.status_in_progress? ? 10 : 0 }.select { |_, value| value.positive? }
      Item.new(todo:, score: points.values.sum, reasons: points.keys) if points.any?
    end

    def deadline(todo, user, today)
      return {} unless todo.due
      days = (todo.due.date_for(user) - today).to_i
      case days
      when ...0 then { "overdue" => 50 + (2 * [ -days, 10 ].min) }
      when 0 then { "due_today" => 50 }
      when 1 then { "due_soon" => 35 }
      when 2..3 then { "due_soon" => 25 }
      when 4..7 then { "due_soon" => 10 }
      else {}
      end
    end

    def rank(item)
      todo = item.todo
      [ -item.score, todo.due ? todo.due.sort_at.to_f : Float::INFINITY, todo.created_at, todo.title, todo.id ]
    end
  end

  # Leaves out to-dos that have since been finished, deleted, or put out of reach.
  def current_items
    todos = Todo.live.where(id: items.pluck("todo_id"), list_id: user.lists.live.select(:id))
                .preload(:assignee, list: :memberships).reject(&:finished?).index_by(&:id)
    items.filter_map do |item|
      todo = todos[item["todo_id"]] and Item.new(todo:, score: item["score"], reasons: item["reasons"])
    end
  end
end
