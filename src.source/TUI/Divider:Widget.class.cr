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
