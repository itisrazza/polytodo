class EventsController < ApplicationController
  include StreamsEvents

  # "after" is what the page had already loaded; the browser sends the header if it has to
  # reconnect.
  def show
    stream_events current_user.list!(params[:list_id]), credential: current_session,
                                                        resume_from: request.headers["Last-Event-ID"] || params[:after]
  end
end
