getter width : Int32
getter height : Int32

def initialize(@width : Int32, @height : Int32)
  raise ArgumentError.new("dimensions must be positive") if @width < 1 || @height < 1
end
