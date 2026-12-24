# Runs often, and prepares recommendations for people whose local time has just passed 5:00.
# Anyone missed gets theirs when they look.
class RecommendationsJob < ApplicationJob
  def perform
    User.distinct.pluck(:time_zone).each do |time_zone|
      now = Time.current.in_time_zone(time_zone)
      next unless now.hour == Recommendation::READY_AT

      User.where(time_zone:).where.not(id: Recommendation.where(date: now.to_date).select(:user_id))
          .find_each { |user| Recommendation.generate(user) }
    end
  end
end
