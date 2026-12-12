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
