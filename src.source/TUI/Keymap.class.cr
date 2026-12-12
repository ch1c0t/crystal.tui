def initialize
  @bindings = {} of String => KeyBinding
end

def bind(key : String, action : Symbol, label : String? = nil, description : String = "") : self
  @bindings[key] = KeyBinding.new(key, action, label || key, description)
  self
end

def unbind(key : String) : Bool
  !@bindings.delete(key).nil?
end

def action_for(key : String) : Symbol?
  @bindings[key]?.try(&.action)
end

def binding_for(key : String) : KeyBinding?
  @bindings[key]?
end

def bindings : Array(KeyBinding)
  @bindings.values.sort_by(&.key)
end

def help_text : String
  bindings.map(&.help_line).join("\n")
end
