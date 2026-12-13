require "queue"
require "sync/mutex"

module TUI
    VERSION = "0.1.0"
  
    def self.max(left : Int32, right : Int32) : Int32
      left > right ? left : right
    end
  
    def self.min(left : Int32, right : Int32) : Int32
      left < right ? left : right
    end
  
    # BGEM does not currently have a dedicated enum source-file type. The enum
    # declarations live in TUI::Enums and are aliased here to retain TUI::Alignment
    # and TUI::Direction as the public API.
    alias Alignment = Enums::Alignment
    alias Direction = Enums::Direction

  struct Rect
    getter x : Int32
    getter y : Int32
    getter width : Int32
    getter height : Int32
    
    def initialize(@x : Int32, @y : Int32, @width : Int32, @height : Int32)
      raise ArgumentError.new("rectangle dimensions cannot be negative") if @width < 0 || @height < 0
    end
    
    def inset(amount : Int32) : Rect
      amount = 0 if amount < 0
      Rect.new(@x + amount, @y + amount, TUI.max(@width - amount * 2, 0), TUI.max(@height - amount * 2, 0))
    end
  end

  struct Dimensions
    getter width : Int32
    getter height : Int32
    
    def initialize(@width : Int32, @height : Int32)
      raise ArgumentError.new("dimensions must be positive") if @width < 1 || @height < 1
    end
  end

  module ANSI
    # ANSI-aware terminal text helpers. Width is measured in terminal cells.
    extend self
    alias Token = Tuple(String, Int32, Bool)

    def tokens(text : String) : Array(Token)
      chars = text.chars
      result = [] of Token
      index = 0
      while index < chars.size
        if chars[index] == '\e'
          ending = sequence_end(chars, index)
          if ending
            result << {chars[index, ending - index].join, 0, true}
            index = ending
          else
            break # incomplete escape sequence: wait for the next streamed chunk
          end
        else
          char = chars[index]
          if char == '\t'
            result << {"    ", 4, false}
          elsif char == '\n' || char == '\r'
            result << {char.to_s, 0, false}
          elsif char.ord < 0x20 || (0x7f..0x9f).includes?(char.ord)
            # Ignore terminal control characters which are not display text.
          else
            result << {char.to_s, char_width(char), false}
          end
          index += 1
        end
      end
      result
    end

    def visible_width(text : String) : Int32
      tokens(text).sum { |token| token[1] }
    end

    def strip(text : String) : String
      String.build do |io|
        tokens(text).each { |token| io << token[0] unless token[2] }
      end
    end

    def truncate(text : String, width : Int32) : String
      return "" if width <= 0
      column = 0
      styles = [] of String
      String.build do |io|
        tokens(text).each do |token, token_width, control|
          if control
            update_styles(styles, token)
            io << token
          elsif token_width > 0
            break if column + token_width > width
            io << token
            column += token_width
          end
        end
        io << "\e[0m" if styles.any? && column > 0
      end
    end

    def wrap(text : String, width : Int32) : Array(String)
      width = 1 if width < 1
      lines = [] of String
      line = String::Builder.new
      styles = [] of String
      column = 0
      tokens(text).each do |token, token_width, control|
        if control
          line << token
          update_styles(styles, token)
        elsif token_width == 0
          line << token
        else
          if column > 0 && column + token_width > width
            line << "\e[0m" if styles.any?
            lines << line.to_s
            line = String::Builder.new
            styles.each { |style| line << style }
            column = 0
          end
          line << token
          column += token_width
        end
      end
      line << "\e[0m" if styles.any?
      lines << line.to_s
      lines
    end

    # Extract a horizontal window by display column while retaining SGR state.
    def slice(text : String, start_column : Int32, width : Int32) : String
      return "" if width <= 0
      start_column = 0 if start_column < 0
      column = 0
      visible_width = 0
      started = false
      styles = [] of String

      String.build do |io|
        tokens(text).each do |token, token_width, control|
          if control
            update_styles(styles, token)
            io << token if started
            next
          end

          if token_width == 0
            io << token if started
            next
          end

          if column + token_width <= start_column
            column += token_width
            next
          end
          if column < start_column
            column += token_width
            next
          end
          break if visible_width + token_width > width

          unless started
            styles.each { |style| io << style }
            started = true
          end
          io << token
          visible_width += token_width
          column += token_width
        end
        io << "\e[0m" if started && styles.any?
      end
    end

    private def sequence_end(chars : Array(Char), start : Int32) : Int32?
      introducer = chars[start + 1]?
      return nil unless introducer
      case introducer
      when '['
        index = start + 2
        while index < chars.size
          return index + 1 if (0x40..0x7e).includes?(chars[index].ord)
          index += 1
        end
      when ']', 'P', 'X', '^', '_'
        index = start + 2
        while index < chars.size
          char = chars[index]
          return index + 1 if introducer == ']' && char == '\a'
          return index + 2 if char == '\e' && chars[index + 1]? == '\\'
          index += 1
        end
      else
        index = start + 1
        while index < chars.size && (0x20..0x2f).includes?(chars[index].ord)
          index += 1
        end
        return index + 1 if index < chars.size && (0x30..0x7e).includes?(chars[index].ord)
      end
      nil
    end

    # Treat a compound reset such as ESC[0;32m as a reset followed by a new style.
    # The complete sequence is retained so wrapped and clipped fragments can replay it.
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

    private def char_width(char : Char) : Int32
      code = char.ord
      return 0 if code < 0x20 || (0x7f..0x9f).includes?(code)
      return 0 if (0x0300..0x036f).includes?(code) || (0x1ab0..0x1aff).includes?(code) ||
                  (0x1dc0..0x1dff).includes?(code) || (0x20d0..0x20ff).includes?(code) ||
                  (0xfe00..0xfe0f).includes?(code) || (0xfe20..0xfe2f).includes?(code) ||
                  (0xe0100..0xe01ef).includes?(code) || code == 0x200d
      return 2 if (0x1100..0x115f).includes?(code) || code == 0x2329 || code == 0x232a ||
                  (0x2e80..0xa4cf).includes?(code) || (0xac00..0xd7a3).includes?(code) ||
                  (0xf900..0xfaff).includes?(code) || (0xfe10..0xfe19).includes?(code) ||
                  (0xfe30..0xfe6f).includes?(code) || (0xff00..0xff60).includes?(code) ||
                  (0xffe0..0xffe6).includes?(code) || (0x1f300..0x1faff).includes?(code) ||
                  (0x20000..0x3fffd).includes?(code)
      1
    end

  end

  class Canvas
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

  end

  abstract class Widget
    abstract def render(canvas : Canvas, bounds : Rect) : Nil
    
    def preferred_width(height : Int32) : Int32
      1
    end
    
    def preferred_height(width : Int32) : Int32
      1
    end
  end

  module Enums
    enum Alignment
      Start
      Center
      End
    end
    
    enum Direction
      Horizontal
      Vertical
    end
  end

  class Text < Widget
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
  end

  class Divider < Widget
    def initialize(@vertical : Bool = false, @character : String = "─")
    end
    
    def preferred_width(height : Int32) : Int32
      @vertical ? 1 : 0
    end
    
    def preferred_height(width : Int32) : Int32
      @vertical ? 0 : 1
    end
    
    def render(canvas : Canvas, bounds : Rect) : Nil
      if @vertical
        bounds.height.times { |offset| canvas.write(bounds.x, bounds.y + offset, "│") }
      elsif bounds.height > 0
        canvas.write(bounds.x, bounds.y, @character * bounds.width, bounds.width)
      end
      nil
    end
  end

  class Spacer < Widget
    def render(canvas : Canvas, bounds : Rect) : Nil
    end
    
    def preferred_width(height : Int32) : Int32
      0
    end
    
    def preferred_height(width : Int32) : Int32
      0
    end
  end

  struct LayoutItem
    getter widget : Widget
    getter flex : Int32
    
    def initialize(@widget : Widget, @flex : Int32 = 0)
      raise ArgumentError.new("flex must be non-negative") if @flex < 0
    end
  end

  class Stack < Widget
    getter direction : Direction
    getter gap : Int32
    
    def initialize(@direction : Direction = Direction::Vertical, @gap : Int32 = 0)
      raise ArgumentError.new("gap must be non-negative") if @gap < 0
      @items = [] of LayoutItem
    end
    
    def add(widget : Widget, flex : Int32 = 0) : self
      @items << LayoutItem.new(widget, flex)
      self
    end
    
    def clear : Nil
      @items.clear
      nil
    end
    
    def size : Int32
      @items.size
    end
    
    def preferred_width(height : Int32) : Int32
      if @direction == Direction::Horizontal
        @items.sum { |item| item.widget.preferred_width(height) } + [@items.size - 1, 0].max * @gap
      else
        @items.max_of? { |item| item.widget.preferred_width(height) } || 1
      end
    end
    
    def preferred_height(width : Int32) : Int32
      if @direction == Direction::Vertical
        @items.sum { |item| item.widget.preferred_height(width) } + [@items.size - 1, 0].max * @gap
      else
        @items.max_of? { |item| item.widget.preferred_height(width) } || 1
      end
    end
    
    def render(canvas : Canvas, bounds : Rect) : Nil
      return if @items.empty?
      horizontal = @direction == Direction::Horizontal
      available = horizontal ? bounds.width : bounds.height
      available -= [@items.size - 1, 0].max * @gap
      available = 0 if available < 0
      natural = @items.sum do |item|
        item.flex == 0 ? (horizontal ? item.widget.preferred_width(bounds.height) : item.widget.preferred_height(bounds.width)) : 0
      end
      remaining_flex = @items.sum(&.flex)
      flexible_space = TUI.max(available - natural, 0)
      cursor = horizontal ? bounds.x : bounds.y
      @items.each do |item|
        extent = if item.flex > 0 && remaining_flex > 0
          item.flex == remaining_flex ? flexible_space : flexible_space * item.flex // remaining_flex
        elsif item.flex == 0
          horizontal ? item.widget.preferred_width(bounds.height) : item.widget.preferred_height(bounds.width)
        else
          0
        end
        extent = TUI.max(extent, 0)
        extent = TUI.min(extent, available)
        child = horizontal ? Rect.new(cursor, bounds.y, extent, bounds.height) : Rect.new(bounds.x, cursor, bounds.width, extent)
        item.widget.render(canvas, child)
        cursor += extent + @gap
        available -= extent
        if item.flex > 0
          flexible_space -= extent
          remaining_flex -= item.flex
        end
      end
      nil
    end
  end

  class Column < Stack
    def initialize(gap : Int32 = 0)
      super(Direction::Vertical, gap)
    end
  end

  class Row < Stack
    def initialize(gap : Int32 = 0)
      super(Direction::Horizontal, gap)
    end
  end

  class Panel < Widget
    getter child : Widget
    getter title : String?
    getter padding : Int32
    getter border : Bool
    
    def initialize(@child : Widget, @title : String? = nil, @padding : Int32 = 0, @border : Bool = true)
      raise ArgumentError.new("padding must be non-negative") if @padding < 0
    end
    
    def render(canvas : Canvas, bounds : Rect) : Nil
      return if bounds.width <= 0 || bounds.height <= 0
      inner = bounds
      if @border && bounds.width >= 2 && bounds.height >= 2
        horizontal = "─" * TUI.max(bounds.width - 2, 0)
        canvas.write(bounds.x, bounds.y, "┌#{horizontal}┐", bounds.width)
        (bounds.y + 1...bounds.y + bounds.height - 1).each do |row|
          canvas.write(bounds.x, row, "│")
          canvas.write(bounds.x + bounds.width - 1, row, "│")
        end
        canvas.write(bounds.x, bounds.y + bounds.height - 1, "└#{horizontal}┘", bounds.width)
        if title = @title
          canvas.write(bounds.x + 2, bounds.y, " #{ANSI.truncate(title, TUI.max(bounds.width - 4, 0))} ")
        end
        inner = Rect.new(bounds.x + 1, bounds.y + 1, bounds.width - 2, bounds.height - 2)
      end
      @child.render(canvas, inner.inset(@padding))
      nil
    end
  end

  class Viewport < Widget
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

  end

  class List < Widget
    getter selected_index : Int32
    getter items : Array(String)
    
    def initialize(items : Array(String) = [] of String)
      @items = items.dup
      @selected_index = 0
      @offset = 0
    end
    
    def replace(items : Array(String)) : Nil
      @items = items.dup
      @selected_index = 0 if @selected_index >= @items.size || @selected_index < 0
      @offset = 0
      nil
    end
    
    def select_index(index : Int32) : Bool
      return false if @items.empty?
      selected = [[index, 0].max, @items.size - 1].min
      changed = selected != @selected_index
      @selected_index = selected
      changed
    end
    
    def move_selection(delta : Int32) : Bool
      select_index(@selected_index + delta)
    end
    
    def selected_item : String?
      @items[@selected_index]?
    end
    
    def preferred_height(width : Int32) : Int32
      @items.size
    end
    
    def render(canvas : Canvas, bounds : Rect) : Nil
      return if bounds.height <= 0 || bounds.width <= 0
      ensure_visible(bounds.height)
      bounds.height.times do |row|
        index = @offset + row
        break if index >= @items.size
        selected = index == @selected_index
        text = (selected ? "› " : "  ") + @items[index]
        canvas.write(bounds.x, bounds.y + row, selected ? "\e[7m#{ANSI.truncate(text, bounds.width)}\e[0m" : ANSI.truncate(text, bounds.width), bounds.width)
      end
      nil
    end
    
    private def ensure_visible(height : Int32) : Nil
      @offset = @selected_index if @selected_index < @offset
      @offset = @selected_index - height + 1 if @selected_index >= @offset + height
      @offset = 0 if @offset < 0
      nil
    end
  end

  class StatusBar < Widget
    getter left : String
    getter right : String
    
    def initialize(@left : String = "", @right : String = "")
    end
    
    def left=(value : String) : String
      @left = value
    end
    
    def right=(value : String) : String
      @right = value
    end
    
    def preferred_height(width : Int32) : Int32
      1
    end
    
    def render(canvas : Canvas, bounds : Rect) : Nil
      return if bounds.height <= 0 || bounds.width <= 0
      left = ANSI.truncate(@left, bounds.width)
      right = ANSI.truncate(@right, bounds.width)
      spaces = TUI.max(bounds.width - ANSI.visible_width(left) - ANSI.visible_width(right), 0)
      canvas.write(bounds.x, bounds.y, left + (" " * spaces) + right, bounds.width)
      nil
    end
  end

  struct Key
    getter name : String
    
    def initialize(@name : String)
    end
    
    def to_s : String
      @name
    end
  end

  class KeyReader
    def initialize(@input : IO)
    end
    
    def read : Key?
      byte = read_byte?
      return nil unless byte
    
      case byte
      when 3 then Key.new("Ctrl+C")
      when 9 then Key.new("Tab")
      when 10, 13 then Key.new("Enter")
      when 8, 127 then Key.new("Backspace")
      when 27 then read_escape_sequence
      else
        if byte >= 1 && byte <= 26
          Key.new("Ctrl+#{('A'.ord + byte.to_i - 1).chr}")
        else
          Key.new(byte.chr.to_s)
        end
      end
    end
    
    private def read_escape_sequence : Key
      first = read_byte?
      return Key.new("Esc") unless first
      if first.to_i == '['.ord || first.to_i == 'O'.ord
        sequence = String.build do |io|
          io << first.chr
          length = 1
          while length < 16
            next_byte = read_byte?
            break unless next_byte
            io << next_byte.chr
            length += 1
            break if (0x40..0x7e).includes?(next_byte.to_i) && length > 1
          end
        end
        key_for_sequence("\e" + sequence)
      else
        Key.new("Alt+#{first.chr.to_s.upcase}")
      end
    end
    
    private def read_byte? : UInt8?
      @input.read_byte
    rescue IO::EOFError
      nil
    end
    
    private def key_for_sequence(sequence : String) : Key
      name = case sequence
             when "\e[A", "\eOA" then "Up"
             when "\e[B", "\eOB" then "Down"
             when "\e[C", "\eOC" then "Right"
             when "\e[D", "\eOD" then "Left"
             when "\e[H", "\eOH", "\e[1~" then "Home"
             when "\e[F", "\eOF", "\e[4~" then "End"
             when "\e[5~" then "PageUp"
             when "\e[6~" then "PageDown"
             when "\e[Z" then "Shift+Tab"
             when "\e[1;5A" then "Ctrl+Up"
             when "\e[1;5B" then "Ctrl+Down"
             when "\e[1;3A" then "Alt+Up"
             when "\e[1;3B" then "Alt+Down"
             when "\e[1;3C" then "Alt+Right"
             when "\e[1;3D" then "Alt+Left"
             when "\e[5;3~" then "Alt+PageUp"
             when "\e[6;3~" then "Alt+PageDown"
             when "\e[1;3H" then "Alt+Home"
             when "\e[1;3F" then "Alt+End"
             else "Unknown"
             end
      Key.new(name)
    end
  end

  struct KeyBinding
    getter key : String
    getter action : Symbol
    getter label : String
    getter description : String
    
    def initialize(@key : String, @action : Symbol, @label : String, @description : String)
    end
    
    def help_line : String
      "#{@label.ljust(16)}#{@description}"
    end
  end

  class Keymap
    def initialize
      @bindings = {} of String => KeyBinding
    end
    
    def bind(key : String, action : Symbol, label : String? = nil, description : String = "") : self
      @bindings[key] = KeyBinding.new(key, action, label || key, description)
      self
    end
    
    def unbind(key : String) : Bool
      !@bindings.delete(key).nil?
    end
    
    def action_for(key : String) : Symbol?
      @bindings[key]?.try(&.action)
    end
    
    def binding_for(key : String) : KeyBinding?
      @bindings[key]?
    end
    
    def bindings : Array(KeyBinding)
      @bindings.values.sort_by(&.key)
    end
    
    def help_text : String
      bindings.map(&.help_line).join("\n")
    end
  end

  module Terminal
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
  end

  class TerminalSession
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
  end

  struct TerminalResized
  end

  abstract class EventEnvelope
    abstract def type_name : String
  end

  class TypedEvent(T) < EventEnvelope
    getter value : T
    
    def initialize(@value : T)
    end
    
    def type_name : String
      T.to_s
    end
  end

  abstract class EventHandler
    abstract def call(event : EventEnvelope) : Bool
  end

  class TypedEventHandler(T) < EventHandler
    def initialize(@handler : Proc(T, Nil))
    end
    
    def call(event : EventEnvelope) : Bool
      typed_event = event.as?(TypedEvent(T))
      return false unless typed_event
    
      @handler.call(typed_event.value)
      true
    end
  end

  class EventQueue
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
  end

  class Application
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
  end
end