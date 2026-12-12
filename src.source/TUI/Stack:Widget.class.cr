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
