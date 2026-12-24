class Api::V1::RecommendationsController < Api::V1::BaseController
  def today
    recommendation = Recommendation.today(current_user)
    items = recommendation.current_items.map { |item| { todo: todo_json(item.todo), score: item.score, reasons: item.reasons } }
    render json: { date: recommendation.date.iso8601, items: }
  end
end
