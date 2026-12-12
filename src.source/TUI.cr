  VERSION = "0.1.0"

  def self.max(left : Int32, right : Int32) : Int32
    left > right ? left : right
  end

  def self.min(left : Int32, right : Int32) : Int32
    left < right ? left : right
  end

  # BGEM does not currently have a dedicated enum source-file type. The enum
  # declarations live in TUI::Enums and are aliased here to retain TUI::Alignment
  # and TUI::Direction as the public API.
  alias Alignment = Enums::Alignment
  alias Direction = Enums::Direction
