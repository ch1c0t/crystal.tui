getter widget : Widget
getter flex : Int32

def initialize(@widget : Widget, @flex : Int32 = 0)
  raise ArgumentError.new("flex must be non-negative") if @flex < 0
end
