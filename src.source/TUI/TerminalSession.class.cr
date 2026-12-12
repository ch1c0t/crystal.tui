@saved_state : String?

def initialize(@input : IO = STDIN, @output : IO = STDOUT)
  @saved_state = nil
  @enabled = false
end

def enable : Nil
  return unless @input.tty?
  state = IO::Memory.new
  status = Process.run("stty", ["-g"], input: @input, output: state, error: Process::Redirect::Close)
  raise "could not read terminal settings" unless status.success?
  @saved_state = state.to_s.strip

  status = Process.run(
    "stty", ["-echo", "-icanon", "-isig", "min", "0", "time", "1"],
    input: @input, output: Process::Redirect::Close, error: Process::Redirect::Close
  )
  raise "could not enable terminal input mode" unless status.success?
  @output.print("\e[?25l")
  @output.flush
  @enabled = true
  nil
rescue ex
  restore
  raise ex
end

def restore : Nil
  if state = @saved_state
    @saved_state = nil
    Process.run("stty", [state], input: @input, output: Process::Redirect::Close, error: Process::Redirect::Close)
  end
  if @enabled
    @output.print("\e[0m\e[?25h")
    @output.flush
    @enabled = false
  end
  nil
rescue
  @enabled = false
  @saved_state = nil
  nil
end
