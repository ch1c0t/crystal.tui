def initialize(@input : IO)
end

def read : Key?
  byte = read_byte?
  return nil unless byte

  case byte
  when 3 then Key.new("Ctrl+C")
  when 9 then Key.new("Tab")
  when 10, 13 then Key.new("Enter")
  when 8, 127 then Key.new("Backspace")
  when 27 then read_escape_sequence
  else
    if byte >= 1 && byte <= 26
      Key.new("Ctrl+#{('A'.ord + byte.to_i - 1).chr}")
    else
      Key.new(byte.chr.to_s)
    end
  end
end

private def read_escape_sequence : Key
  first = read_byte?
  return Key.new("Esc") unless first
  if first.to_i == '['.ord || first.to_i == 'O'.ord
    sequence = String.build do |io|
      io << first.chr
      length = 1
      while length < 16
        next_byte = read_byte?
        break unless next_byte
        io << next_byte.chr
        length += 1
        break if (0x40..0x7e).includes?(next_byte.to_i) && length > 1
      end
    end
    key_for_sequence("\e" + sequence)
  else
    Key.new("Alt+#{first.chr.to_s.upcase}")
  end
end

private def read_byte? : UInt8?
  @input.read_byte
rescue IO::EOFError
  nil
end

private def key_for_sequence(sequence : String) : Key
  name = case sequence
         when "\e[A", "\eOA" then "Up"
         when "\e[B", "\eOB" then "Down"
         when "\e[C", "\eOC" then "Right"
         when "\e[D", "\eOD" then "Left"
         when "\e[H", "\eOH", "\e[1~" then "Home"
         when "\e[F", "\eOF", "\e[4~" then "End"
         when "\e[5~" then "PageUp"
         when "\e[6~" then "PageDown"
         when "\e[Z" then "Shift+Tab"
         when "\e[1;5A" then "Ctrl+Up"
         when "\e[1;5B" then "Ctrl+Down"
         when "\e[1;3A" then "Alt+Up"
         when "\e[1;3B" then "Alt+Down"
         when "\e[1;3C" then "Alt+Right"
         when "\e[1;3D" then "Alt+Left"
         when "\e[5;3~" then "Alt+PageUp"
         when "\e[6;3~" then "Alt+PageDown"
         when "\e[1;3H" then "Alt+Home"
         when "\e[1;3F" then "Alt+End"
         else "Unknown"
         end
  Key.new(name)
end
