extend self

def size(input : IO = STDIN) : Dimensions
  buffer = IO::Memory.new
  status = Process.run("stty", ["size"], input: input, output: buffer, error: Process::Redirect::Close)
  if status.success?
    values = buffer.to_s.split
    if values.size == 2
      height = values[0].to_i?
      width = values[1].to_i?
      return Dimensions.new(width, height) if width && height && width > 0 && height > 0
    end
  end
  Dimensions.new(TUI.max(ENV["COLUMNS"]?.try(&.to_i?) || 80, 1), TUI.max(ENV["LINES"]?.try(&.to_i?) || 24, 1))
rescue
  Dimensions.new(80, 24)
end
