# Sends live updates for lists to browsers and API clients.
#
# Streams stay open for as long as someone is looking, so they can't each hold a web
# server thread. Instead the server hands over the socket, and one thread per process
# writes to all of them. Postgres tells that thread about changes made by any process.
class EventHub
  ACCESS_CHECK = 3 # seconds
  KEEP_ALIVE = 15
  HEADERS = [ "HTTP/1.1 200 OK", "Content-Type: text/event-stream", "Cache-Control: no-store",
              "Connection: close", "X-Accel-Buffering: no", "", "" ].join("\r\n").freeze

  Stream = Struct.new(:socket, :list_id, :user_id, :credential, :seq, :resume_from)

  class << self
    # One hub for each process, since threads don't survive a fork.
    def instance
      @lock ||= Mutex.new
      @lock.synchronize { @hub&.pid == Process.pid ? @hub : @hub = new }
    end
  end

  attr_reader :pid

  def initialize
    @pid = Process.pid
    @arrivals = Queue.new
    @streams = []
    @thread = Thread.new { run }
    @thread.name = "event hub"
    @thread.report_on_exception = false
  end

  # credential is the session or token that opened the stream. resume_from is the last
  # event the client saw, if it's reconnecting.
  def add(socket, list:, user:, credential:, resume_from: nil)
    @arrivals << Stream.new(socket, list.id, user.id, credential, nil, resume_from)
  end

  private

  def run
    loop do
      ActiveRecord::Base.connection_pool.with_connection { |connection| listen(connection) }
    rescue StandardError => error
      Rails.logger.error("Live updates interrupted: #{error.class}")
      # Clients reconnect, and catch up from the last event they saw.
      close(@streams.dup)
      sleep 1
    end
  end

  def listen(connection)
    connection.execute("LISTEN #{Activity::CHANNEL}")
    checked = pinged = now
    loop do
      changed = notifications(connection.raw_connection)
      arrived = Array.new(@arrivals.size) { @arrivals.pop }
      arrived.each { |stream| @streams << stream if start(stream) }

      deliver(@streams.select { |stream| changed.include?(stream.list_id) } | arrived)
      if now - checked >= ACCESS_CHECK
        close(@streams.reject { |stream| allowed?(stream) })
        checked = now
      end
      if now - pinged >= KEEP_ALIVE
        @streams.dup.each { |stream| write(stream, ": still here\n\n") }
        pinged = now
      end
    end
  ensure
    # Don't return a listening connection to the pool.
    connection.disconnect!
  end

  def notifications(raw)
    lists = Set.new
    timeout = 0.25
    while raw.wait_for_notify(timeout) { |_channel, _pid, list_id| lists << list_id }
      timeout = 0
    end
    lists
  end

  def start(stream)
    current, purged_through = List.where(id: stream.list_id).pick(:change_seq, :purged_through)
    return close([ stream ]) unless current && write(stream, "#{HEADERS}: connected\n\n")

    stream.seq = stream.resume_from || current
    unless stream.seq.between?(purged_through, current)
      stream.seq = current
      write(stream, event(current, type: "reset"))
    end
    true
  end

  def deliver(streams)
    streams.each do |stream|
      next unless @streams.include?(stream)
      next close([ stream ]) unless allowed?(stream)

      Activity.where(list_id: stream.list_id, seq: (stream.seq + 1)..).order(:seq).each do |activity|
        data = { type: activity.action, id: activity.subject_id, version: activity.version }
        break unless write(stream, event(activity.seq, **data))
        stream.seq = activity.seq
      end
    end
  end

  def allowed?(stream)
    stream.credential.class.active.exists?(stream.credential.id) &&
      List.live.joins(:memberships).exists?(id: stream.list_id, memberships: { user_id: stream.user_id })
  end

  def event(id, **data) = "id: #{id}\ndata: #{data.to_json}\n\n"

  # A client too slow to keep up is dropped, rather than holding up everyone else.
  def write(stream, text)
    return true if stream.socket.write_nonblock(text, exception: false) == text.bytesize
    close([ stream ])
  rescue IOError, SystemCallError
    close([ stream ])
  end

  # Returns false, so that a write that ends in closing reads as a failure.
  def close(streams)
    streams.each do |stream|
      @streams.delete(stream)
      stream.socket.close
    rescue IOError, SystemCallError
      nil
    end
    false
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
