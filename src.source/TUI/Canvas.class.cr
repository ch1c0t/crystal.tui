# A cell-based buffer; widgets never write directly to a terminal.
getter width : Int32
getter height : Int32

@cells : Array(Array(String))
@styles : Array(Array(String))

def initialize(@width : Int32, @height : Int32)
  raise ArgumentError.new("canvas dimensions must be positive") if @width < 1 || @height < 1
  @cells = Array.new(@height) { Array.new(@width, " ") }
  @styles = Array.new(@height) { Array.new(@width, "") }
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
    end
  end
  nil
end

# Reconstruct SGR transitions while joining cells. This keeps a colored run
# contiguous instead of inserting a reset after every character.
def line(y : Int32) : String
  return "" if y < 0 || y >= @height

  String.build do |io|
    active_styles = ""
    @cells[y].each_with_index do |cell, column|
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

def to_s : String
  @cells.map_with_index { |_, row| line(row) }.join("\n")
end

private def update_styles(styles : Array(String), sequence : String) : Nil
  return unless sequence.starts_with?("\e[") && sequence.ends_with?("m")

  parameters = sequence[2...-1].split(';')
  reset_seen = false
  style_after_reset = false

  parameters.each do |parameter|
    if parameter.empty? || parameter == "0"
      reset_seen = true
      style_after_reset = false
    elsif reset_seen
      style_after_reset = true
    end
  end

  if reset_seen
    styles.clear
    styles << sequence if style_after_reset
  else
    styles << sequence
  end
  nil
end
