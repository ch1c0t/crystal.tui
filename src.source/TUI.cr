  VERSION = "0.1.0"

  def self.max(left : Int32, right : Int32) : Int32
    left > right ? left : right
  end

  def self.min(left : Int32, right : Int32) : Int32
    left < right ? left : right
  end
