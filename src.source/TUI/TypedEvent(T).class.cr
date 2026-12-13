getter value : T

def initialize(@value : T)
end

def type_name : String
  T.to_s
end
