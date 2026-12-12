getter key : String
getter action : Symbol
getter label : String
getter description : String

def initialize(@key : String, @action : Symbol, @label : String, @description : String)
end

def help_line : String
  "#{@label.ljust(16)}#{@description}"
end
