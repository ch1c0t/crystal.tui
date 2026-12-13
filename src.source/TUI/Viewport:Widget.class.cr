# A scrollable text buffer suitable for streaming command output.
# Scrolling is measured in rendered rows, so wrapping does not distort pages.
getter offset : Int32
getter follow_tail : Bool
getter wrap : Bool
getter horizontal_offset : Int32

def initialize(lines : Array(String) = [] of String, @wrap : Bool = true)
  @lines = lines.dup
  @offset = 0
  @horizontal_offset = 0
  @follow_tail = true
  @trailing_newline = false
  @last_width = 80
  @last_height = 1
end

def set_content(text : String) : Nil
  normalized = text.gsub("\r\n", "\n").gsub('\r', '\n')
  @lines = normalized.empty? ? [] of String : normalized.split('\n', remove_empty: false)
  @trailing_newline = normalized.ends_with?("\n")
  @lines.pop if @trailing_newline && @lines.size > 0 && @lines.last.empty?
  @offset = 0
  @horizontal_offset = 0
  @follow_tail = true
  nil
end

def replace_lines(lines : Array(String)) : Nil
  @lines = lines.dup
  @offset = 0
  @horizontal_offset = 0
  @follow_tail = true
  @trailing_newline = false
  nil
end

# Append a PTY/output chunk. Chunks often split in the middle of a logical
# line, so the first fragment completes the current final line.
def append(text : String) : Nil
  return if text.empty?
  previous_rows = rendered_row_entries.size
  normalized = text.gsub("\r\n", "\n").gsub('\r', '\n')
  ends_with_newline = normalized.ends_with?("\n")
  fragments = normalized.split('\n', remove_empty: false)
  fragments.pop if ends_with_newline && fragments.size > 0

  if @lines.empty? || @trailing_newline
    @lines << (fragments.shift? || "")
  else
    @lines[@lines.size - 1] += (fragments.shift? || "")
  end
  fragments.each { |fragment| @lines << fragment }
  @trailing_newline = ends_with_newline

  updated_rows = rendered_row_entries.size
  if @follow_tail
    @offset = 0
  else
    @offset += TUI.max(updated_rows - previous_rows, 0)
    clamp_offset
  end
  nil
end

def scroll_up(rows : Int32 = 1) : Bool
  previous = @offset
  @offset += TUI.max(rows, 1)
  @follow_tail = false
  clamp_offset
  previous != @offset
end

def scroll_down(rows : Int32 = 1) : Bool
  previous = @offset
  @offset -= TUI.max(rows, 1)
  clamp_offset
  @follow_tail = @offset == 0
  previous != @offset
end

def page_up(height : Int32) : Bool
  scroll_up(TUI.max(height - 1, 1))
end

def page_down(height : Int32) : Bool
  scroll_down(TUI.max(height - 1, 1))
end

def scroll_left(columns : Int32 = 1) : Bool
  previous = @horizontal_offset
  @horizontal_offset = TUI.max(@horizontal_offset - TUI.max(columns, 1), 0)
  previous != @horizontal_offset
end

def scroll_right(columns : Int32 = 1) : Bool
  previous = @horizontal_offset
  @horizontal_offset = TUI.min(@horizontal_offset + TUI.max(columns, 1), maximum_horizontal_offset)
  previous != @horizontal_offset
end

def scroll_to_start : Bool
  previous = @horizontal_offset
  @horizontal_offset = 0
  previous != @horizontal_offset
end

def scroll_to_end : Bool
  previous = @horizontal_offset
  @horizontal_offset = maximum_horizontal_offset
  previous != @horizontal_offset
end

def toggle_wrap : Bool
  @wrap = !@wrap
  @horizontal_offset = 0
  @offset = 0
  @follow_tail = true
  @wrap
end

def to_bottom : Nil
  @offset = 0
  @follow_tail = true
  nil
end

def line_count : Int32
  @lines.size
end

def rendered_row_count : Int32
  rendered_row_entries.size
end

# Return the one-based logical line numbers represented by the current viewport.
# Nil values mean that the viewport has no visible data rows.
def visible_line_range : Tuple(Int32?, Int32?)
  rows = rendered_row_entries
  ending = rows.size - @offset
  beginning = TUI.max(ending - @last_height, 0)
  visible = rows[beginning...ending]
  {
    visible.first?.try { |row| row[1] + 1 },
    visible.last?.try { |row| row[1] + 1 },
  }
end

def preferred_height(width : Int32) : Int32
  @lines.sum { |line| @wrap ? ANSI.wrap(line, TUI.max(width, 1)).size : 1 }
end

def render(canvas : Canvas, bounds : Rect) : Nil
  return if bounds.height <= 0 || bounds.width <= 0

  @last_width = bounds.width
  @last_height = bounds.height
  maximum_horizontal = maximum_horizontal_offset
  @horizontal_offset = TUI.min(@horizontal_offset, maximum_horizontal)
  rows = rendered_row_entries
  clamp_offset(rows.size, bounds.height)

  ending = rows.size - @offset
  beginning = TUI.max(ending - bounds.height, 0)
  rows[beginning...ending].each_with_index do |row, index|
    canvas.write(bounds.x, bounds.y + index, row[0], bounds.width)
  end
  nil
end

private def rendered_row_entries : Array(Tuple(String, Int32))
  rows = [] of Tuple(String, Int32)
  @lines.each_with_index do |line, index|
    if @wrap
      ANSI.wrap(line, TUI.max(@last_width, 1)).each { |row| rows << {row, index} }
    else
      rows << {ANSI.slice(line, @horizontal_offset, @last_width), index}
    end
  end
  rows
end

private def maximum_horizontal_offset : Int32
  return 0 if @wrap
  widest = @lines.max_of? { |line| ANSI.visible_width(line) } || 0
  TUI.max(widest - @last_width, 0)
end

private def clamp_offset(row_count : Int32 = rendered_row_entries.size, height : Int32 = @last_height) : Nil
  maximum = TUI.max(row_count - height, 0)
  @offset = 0 if @offset < 0
  @offset = maximum if @offset > maximum
  nil
end
