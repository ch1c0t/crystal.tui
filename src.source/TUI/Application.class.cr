getter keymap : Keymap
getter running : Bool
getter events : EventQueue

def initialize(@root : Widget, @input : IO = STDIN, @output : IO = STDOUT, @keymap : Keymap = Keymap.new)
  @handlers = {} of Symbol => Proc(Nil)
  @running = false
  @dirty = true
  @dirty_mutex = Sync::Mutex.new
  @terminal = TerminalSession.new(@input, @output)
  @events = EventQueue.new

  # Physical keyboard input and terminal notifications enter the same
  # dispatcher as application-defined events.
  @events.on(Key) { |key| handle(key); nil }
  @events.on(TerminalResized) { |_| invalidate; nil }
end

def root : Widget
  @root
end

def root=(widget : Widget) : Widget
  @root = widget
  invalidate
  widget
end

def on(action : Symbol, &handler) : Nil
  @handlers[action] = ->{
    handler.call
    nil
  }
  nil
end

# Register a handler for one concrete event type. Multiple handlers for the
# same type run in registration order.
def on_event(type : T.class, &handler : T -> R) : self forall T, R
  @events.on(type, &handler)
  self
end

# Called with the type name when no on_event handler matches an event.
def on_unhandled_event(&handler : String -> R) : self forall R
  @events.on_unhandled(&handler)
  self
end

# Publish from a keyboard-independent producer such as a stream consumer.
def publish(event : T) : Bool forall T
  @events.push(event)
end

# Synchronous dispatch is useful for tests and direct integrations. Normal
# application producers should publish to events so dispatch remains ordered.
def dispatch_event(event : T) : Bool forall T
  handled = @events.dispatch(event)
  invalidate if handled
  handled
end

def invalidate : Nil
  @dirty_mutex.synchronize { @dirty = true }
  nil
end

def stop : Nil
  @running = false
  @events.close
  nil
end

# Preserve the immediate key-handling API for callers and existing specs.
def handle(key : Key) : Bool
  return stop_and_handled if key.name == "Ctrl+C"
  action = @keymap.action_for(key.name)
  return false unless action
  handler = @handlers[action]?
  return false unless handler
  handler.call
  invalidate
  true
end

def render : Nil
  dimensions = Terminal.size(@input)
  render(@output, dimensions.height, dimensions.width)
end

def render(io : IO, height : Int32, width : Int32) : Nil
  canvas = Canvas.new(TUI.max(width, 1), TUI.max(height, 1))
  @root.render(canvas, Rect.new(0, 0, canvas.width, canvas.height))
  canvas.height.times do |row|
    io.print("\e[#{row + 1};1H")
    io.print(canvas.line(row))
    io.print("\e[0K")
  end
  io.flush
  @dirty_mutex.synchronize { @dirty = false }
  nil
end

def run : Nil
  raise "TUI::Application requires a TTY input" unless @input.tty?
  @running = true
  @terminal.enable

  Signal::WINCH.trap do
    @events.push(TerminalResized.new)
    nil
  end
  Signal::INT.trap do
    @events.close
    nil
  end
  Signal::TERM.trap do
    @events.close
    nil
  end

  reader = KeyReader.new(@input)
  spawn do
    begin
      loop do
        key = reader.read
        break unless key
        break unless @events.push(key)
      end
    ensure
      # EOF or application shutdown must wake a consumer blocked in pop.
      @events.close
    end
  end

  begin
    render
    while @running
      begin
        handled = @events.dispatch_next
        invalidate if handled
        render_if_dirty
      rescue Queue::ClosedError
        @running = false
      end
    end
  ensure
    @running = false
    @events.close
    Signal::WINCH.reset
    Signal::INT.reset
    Signal::TERM.reset
    @terminal.restore
  end
  nil
end

private def render_if_dirty : Nil
  dirty = @dirty_mutex.synchronize do
    changed = @dirty
    @dirty = false
    changed
  end
  render if dirty
  nil
end

private def stop_and_handled : Bool
  stop
  true
end
