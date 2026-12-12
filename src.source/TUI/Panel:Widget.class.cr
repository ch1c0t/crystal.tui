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
