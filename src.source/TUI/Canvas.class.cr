# A cell-based buffer; widgets never write directly to a terminal.
getter width : Int32
getter height : Int32

@cells : Array(Array(String))

def initialize(@width : Int32, @height : Int32)
  raise ArgumentError.new("canvas dimensions must be positive") if @width < 1 || @height < 1
  @cells = Array.new(@height) { Array.new(@width, " ") }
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
      if token.starts_with?("\e[") && token.ends_with?("m")
        params = token[2...-1]
        first = params.split(';').first?
        if first.nil? || first.empty? || first == "0"
          styles.clear
        else
          styles << token
        end
      end
    elsif token_width == 0
      next if token == "\n" || token == "\r"
      previous = column - 1
      while previous >= x && @cells[y][previous].empty?
        previous -= 1
      end
      if previous >= x
        existing = @cells[y][previous]
        @cells[y][previous] = if existing.ends_with?("\e[0m")
          existing[0...-4] + token + "\e[0m"
        else
          existing + token
        end
      end
    elsif token_width > 0
      break if column + token_width > x + limit
      @cells[y][column] = styles.empty? ? token : styles.join + token + "\e[0m"
      (1...token_width).each { |offset| @cells[y][column + offset] = "" }
      column += token_width
    end
  end
  nil
end

def line(y : Int32) : String
  return "" if y < 0 || y >= @height
  @cells[y].join
end

def to_s : String
  @cells.map(&.join).join("\n")
end
