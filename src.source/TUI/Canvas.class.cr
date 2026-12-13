# A cell-based buffer; widgets never write directly to a terminal.
getter width : Int32
getter height : Int32

@cells : Array(Array(String))
@styles : Array(Array(String))
@written_widths : Array(Int32)

def initialize(@width : Int32, @height : Int32)
  raise ArgumentError.new("canvas dimensions must be positive") if @width < 1 || @height < 1
  @cells = Array.new(@height) { Array.new(@width, " ") }
  @styles = Array.new(@height) { Array.new(@width, "") }
  @written_widths = Array.new(@height, 0)
end

def write(x : Int32, y : Int32, text : String, max_width : Int32? = nil) : Nil
  return if y < 0 || y >= @height || x >= @width
  x = 0 if x < 0
  limit = TUI.min(max_width || (@width - x), @width - x)
  return if limit <= 0
  column = x
  styles = [] of String

  ANSI.tokens(text).each do |token, token_width, control|
    if control
      update_styles(styles, token)
    elsif token_width == 0
      next if token == "\n" || token == "\r"
      previous = column - 1
      while previous >= x && @cells[y][previous].empty?
        previous -= 1
      end
      if previous >= x
        @cells[y][previous] += token
      end
    elsif token_width > 0
      break if column + token_width > x + limit
      @cells[y][column] = token
      @styles[y][column] = styles.join
      (1...token_width).each do |offset|
        @cells[y][column + offset] = ""
        @styles[y][column + offset] = styles.join
      end
      column += token_width
      @written_widths[y] = TUI.max(@written_widths[y], column)
    end
  end
  nil
end

# Reconstruct SGR transitions while joining cells. This keeps a colored run
# contiguous instead of inserting a reset after every character.
def line(y : Int32) : String
  return "" if y < 0 || y >= @height
  render_line(y, @width)
end

# Return only columns written by a widget, preserving intentional trailing spaces.
def content_line(y : Int32) : String
  return "" if y < 0 || y >= @height
  render_line(y, @written_widths[y])
end

def to_s : String
  @cells.map_with_index { |_, row| line(row) }.join("\n")
end

private def render_line(y : Int32, width : Int32) : String
  String.build do |io|
    active_styles = ""
    width.times do |column|
      cell = @cells[y][column]
      next if cell.empty?

      styles = @styles[y][column]
      if styles != active_styles
        io << "\e[0m" unless active_styles.empty?
        io << styles unless styles.empty?
        active_styles = styles
      end
      io << cell
    end
    io << "\e[0m" unless active_styles.empty?
  end
end

private def update_styles(styles : Array(String), sequence : String) : Nil
  return unless sequence.starts_with?("\e[") && sequence.ends_with?("m")

  parameters = sequence[2...-1].split(';')
  reset_seen = false
  style_after_reset = false
  index = 0
  while index < parameters.size
    parameter = parameters[index]
    case parameter
    when "", "0"
      reset_seen = true
      style_after_reset = false
    when "38", "48", "58"
      style_after_reset = true if reset_seen
      mode = parameters[index + 1]?
      case mode
      when "5"
        index += 2 # Skip the palette index; zero is not an SGR reset here.
      when "2"
        # Also accept the optional empty color-space field in 38;2;;r;g;b.
        index += parameters[index + 2]? == "" ? 5 : 4
      end
    else
      style_after_reset = true if reset_seen
    end
    index += 1
  end

  if reset_seen
    styles.clear
    styles << sequence if style_after_reset
  else
    styles << sequence
  end
  nil
end
