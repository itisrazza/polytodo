class Api::V1::EventsController < Api::V1::BaseController
  include StreamsEvents

  def show
    stream_events current_user.list!(params[:list_id]), credential: current_token,
                                                        resume_from: request.headers["Last-Event-ID"]
  end
end
