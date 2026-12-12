getter keymap : Keymap
getter running : Bool

def initialize(@root : Widget, @input : IO = STDIN, @output : IO = STDOUT, @keymap : Keymap = Keymap.new)
  @handlers = {} of Symbol => Proc(Nil)
  @running = false
  @dirty = true
  @dirty_mutex = Sync::Mutex.new
  @terminal = TerminalSession.new(@input, @output)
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

def invalidate : Nil
  @dirty_mutex.synchronize { @dirty = true }
  nil
end

def stop : Nil
  @running = false
  nil
end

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
    @dirty = true
    nil
  end
  Signal::INT.trap do
    @running = false
    nil
  end
  Signal::TERM.trap do
    @running = false
    nil
  end
  reader = KeyReader.new(@input)
  begin
    render
    while @running
      if key = reader.read
        handle(key)
      else
        # Yield to other fibers while waiting for input. External producers
        # update widgets and call invalidate; an idle input loop must not
        # starve those updates by polling a non-blocking TTY continuously.
        Fiber.sleep(10.milliseconds)
      end
      render_if_dirty
    end
  ensure
    @running = false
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
