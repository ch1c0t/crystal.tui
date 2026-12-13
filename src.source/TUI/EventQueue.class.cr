def initialize
  @queue = ::Queue(EventEnvelope).new
  @queue_mutex = Sync::Mutex.new
  @closed = false
  @handlers = [] of EventHandler
  @handlers_mutex = Sync::Mutex.new
  @on_unhandled = nil.as(Proc(String, Nil)?)
end

def closed? : Bool
  @queue_mutex.synchronize { @closed }
end

def size : Int32
  @queue.size
end

# Enqueue any Crystal value type. A typed envelope keeps the queue
# heterogeneous without forcing user events to inherit from a base class.
def push(event : T) : Bool forall T
  @queue_mutex.synchronize do
    if @closed
      false
    else
      @queue.push(TypedEvent(T).new(event))
      true
    end
  end
end

# Register a handler for the exact type used when the event was published.
# Registration order is also handler invocation order.
def on(type : T.class, &handler : T -> R) : self forall T, R
  callback = ->(event : T) do
    handler.call(event)
    nil
  end
  @handlers_mutex.synchronize do
    @handlers << TypedEventHandler(T).new(callback)
  end
  self
end

def on_unhandled(&handler : String -> R) : self forall R
  callback = ->(type_name : String) do
    handler.call(type_name)
    nil
  end
  @handlers_mutex.synchronize do
    @on_unhandled = callback
  end
  self
end

def close : Nil
  @queue_mutex.synchronize do
    unless @closed
      @closed = true
      @queue.close
    end
  end
end

# Dispatch the next event, blocking until one is available. Closing the queue
# drains already-published events before Queue::ClosedError is raised.
def dispatch_next : Bool
  dispatch_envelope(@queue.pop)
end

# Dispatch synchronously without adding the event to the queue.
def dispatch(event : T) : Bool forall T
  dispatch_envelope(TypedEvent(T).new(event))
end

private def dispatch_envelope(event : EventEnvelope) : Bool
  handlers, on_unhandled = @handlers_mutex.synchronize do
    {@handlers.dup, @on_unhandled}
  end

  handled = false
  handlers.each do |handler|
    handled = handler.call(event) || handled
  end

  on_unhandled.try(&.call(event.type_name)) unless handled
  handled
end
