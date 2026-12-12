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
