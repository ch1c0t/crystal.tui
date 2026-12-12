getter value : String
getter alignment : Alignment
getter wrap : Bool

def initialize(@value : String, @alignment : Alignment = Alignment::Start, @wrap : Bool = true)
end

def value=(value : String) : String
  @value = value
end

def preferred_width(height : Int32) : Int32
  lines.max_of? { |line| ANSI.visible_width(line) } || 1
end

def preferred_height(width : Int32) : Int32
  lines.sum { |line| @wrap ? ANSI.wrap(line, width).size : 1 }
end

def render(canvas : Canvas, bounds : Rect) : Nil
  return if bounds.width <= 0 || bounds.height <= 0
  row = bounds.y
  lines.each do |line|
    visible = @wrap ? ANSI.wrap(line, bounds.width) : [ANSI.truncate(line, bounds.width)]
    visible.each do |part|
      break if row >= bounds.y + bounds.height
      width = ANSI.visible_width(part)
      offset = case @alignment
               when Alignment::Center then TUI.max((bounds.width - width) // 2, 0)
               when Alignment::End    then TUI.max(bounds.width - width, 0)
               else 0
               end
      canvas.write(bounds.x + offset, row, part, bounds.width - offset)
      row += 1
    end
    break if row >= bounds.y + bounds.height
  end
  nil
end

private def lines : Array(String)
  @value.gsub("\r\n", "\n").gsub('\r', '\n').split('\n', remove_empty: false)
end
