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
