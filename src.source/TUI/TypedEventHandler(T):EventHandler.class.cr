def initialize(@handler : Proc(T, Nil))
end

def call(event : EventEnvelope) : Bool
  typed_event = event.as?(TypedEvent(T))
  return false unless typed_event

  @handler.call(typed_event.value)
  true
end
