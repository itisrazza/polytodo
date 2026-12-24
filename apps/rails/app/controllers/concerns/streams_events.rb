module StreamsEvents
  private

  def stream_events(list, credential:, resume_from: nil)
    resume_from = Integer(resume_from, 10, exception: false) if resume_from
    request.env.fetch("rack.hijack").call
    EventHub.instance.add(request.env.fetch("rack.hijack_io"), list:, user: current_user, credential:, resume_from:)
    head :ok # ignored by the server, now that the socket is ours
  end
end
