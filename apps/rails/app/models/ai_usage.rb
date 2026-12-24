class AiUsage < ApplicationRecord
  DAILY_LIMIT = Integer(ENV.fetch("AI_DAILY_LIMIT", 50))
  LIFETIME = 2.days

  # Counts one more request, unless the user has reached the limit. Days are in UTC, so that
  # changing time zones doesn't start a new one.
  def self.claim(user)
    sql = <<~SQL
      INSERT INTO ai_usages (user_id, date, requests, created_at) VALUES (:user_id, :date, 1, :now)
      ON CONFLICT (user_id, date) DO UPDATE SET requests = ai_usages.requests + 1 WHERE ai_usages.requests < :limit
      RETURNING requests
    SQL
    now = Time.current
    connection.select_value(sanitize_sql([ sql, { user_id: user.id, date: now.utc.to_date, now:, limit: DAILY_LIMIT } ])).present?
  end
end
