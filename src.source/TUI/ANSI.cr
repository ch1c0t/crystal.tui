# ANSI-aware terminal text helpers. Width is measured in terminal cells.
extend self
alias Token = Tuple(String, Int32, Bool)

def tokens(text : String) : Array(Token)
  chars = text.chars
  result = [] of Token
  index = 0
  while index < chars.size
    if chars[index] == '\e'
      ending = sequence_end(chars, index)
      if ending
        result << {chars[index, ending - index].join, 0, true}
        index = ending
      else
        break # incomplete escape sequence: wait for the next streamed chunk
      end
    else
      char = chars[index]
      if char == '\t'
        result << {"    ", 4, false}
      elsif char == '\n' || char == '\r'
        result << {char.to_s, 0, false}
      elsif char.ord < 0x20 || (0x7f..0x9f).includes?(char.ord)
        # Ignore terminal control characters which are not display text.
      else
        result << {char.to_s, char_width(char), false}
      end
      index += 1
    end
  end
  result
end

def visible_width(text : String) : Int32
  tokens(text).sum { |token| token[1] }
end

def strip(text : String) : String
  String.build do |io|
    tokens(text).each { |token| io << token[0] unless token[2] }
  end
end

def truncate(text : String, width : Int32) : String
  return "" if width <= 0
  column = 0
  styles = [] of String
  String.build do |io|
    tokens(text).each do |token, token_width, control|
      if control
        update_styles(styles, token)
        io << token
      elsif token_width > 0
        break if column + token_width > width
        io << token
        column += token_width
      end
    end
    io << "\e[0m" if styles.any? && column > 0
  end
end

def wrap(text : String, width : Int32) : Array(String)
  width = 1 if width < 1
  lines = [] of String
  line = String::Builder.new
  styles = [] of String
  column = 0
  tokens(text).each do |token, token_width, control|
    if control
      line << token
      update_styles(styles, token)
    elsif token_width == 0
      line << token
    else
      if column > 0 && column + token_width > width
        line << "\e[0m" if styles.any?
        lines << line.to_s
        line = String::Builder.new
        styles.each { |style| line << style }
        column = 0
      end
      line << token
      column += token_width
    end
  end
  line << "\e[0m" if styles.any?
  lines << line.to_s
  lines
end

# Extract a horizontal window by display column while retaining SGR state.
def slice(text : String, start_column : Int32, width : Int32) : String
  return "" if width <= 0
  start_column = 0 if start_column < 0
  column = 0
  visible_width = 0
  started = false
  styles = [] of String

  String.build do |io|
    tokens(text).each do |token, token_width, control|
      if control
        update_styles(styles, token)
        io << token if started
        next
      end

      if token_width == 0
        io << token if started
        next
      end

      if column + token_width <= start_column
        column += token_width
        next
      end
      if column < start_column
        column += token_width
        next
      end
      break if visible_width + token_width > width

      unless started
        styles.each { |style| io << style }
        started = true
      end
      io << token
      visible_width += token_width
      column += token_width
    end
    io << "\e[0m" if started && styles.any?
  end
end

private def sequence_end(chars : Array(Char), start : Int32) : Int32?
  introducer = chars[start + 1]?
  return nil unless introducer
  case introducer
  when '['
    index = start + 2
    while index < chars.size
      return index + 1 if (0x40..0x7e).includes?(chars[index].ord)
      index += 1
    end
  when ']', 'P', 'X', '^', '_'
    index = start + 2
    while index < chars.size
      char = chars[index]
      return index + 1 if introducer == ']' && char == '\a'
      return index + 2 if char == '\e' && chars[index + 1]? == '\\'
      index += 1
    end
  else
    index = start + 1
    while index < chars.size && (0x20..0x2f).includes?(chars[index].ord)
      index += 1
    end
    return index + 1 if index < chars.size && (0x30..0x7e).includes?(chars[index].ord)
  end
  nil
end

# Treat a compound reset such as ESC[0;32m as a reset followed by a new style.
# The complete sequence is retained so wrapped and clipped fragments can replay it.
private def update_styles(styles : Array(String), sequence : String) : Nil
  return unless sequence.starts_with?("\e[") && sequence.ends_with?("m")

  parameters = sequence[2...-1].split(';')
  reset_seen = false
  style_after_reset = false
  index = 0
  while index < parameters.size
    parameter = parameters[index]
    case parameter
    when "", "0"
      reset_seen = true
      style_after_reset = false
    when "38", "48", "58"
      style_after_reset = true if reset_seen
      mode = parameters[index + 1]?
      case mode
      when "5"
        index += 2 # Skip the palette index; zero is not an SGR reset here.
      when "2"
        # Also accept the optional empty color-space field in 38;2;;r;g;b.
        index += parameters[index + 2]? == "" ? 5 : 4
      end
    else
      style_after_reset = true if reset_seen
    end
    index += 1
  end

  if reset_seen
    styles.clear
    styles << sequence if style_after_reset
  else
    styles << sequence
  end
  nil
end

private def char_width(char : Char) : Int32
  code = char.ord
  return 0 if code < 0x20 || (0x7f..0x9f).includes?(code)
  return 0 if (0x0300..0x036f).includes?(code) || (0x1ab0..0x1aff).includes?(code) ||
              (0x1dc0..0x1dff).includes?(code) || (0x20d0..0x20ff).includes?(code) ||
              (0xfe00..0xfe0f).includes?(code) || (0xfe20..0xfe2f).includes?(code) ||
              (0xe0100..0xe01ef).includes?(code) || code == 0x200d
  return 2 if (0x1100..0x115f).includes?(code) || code == 0x2329 || code == 0x232a ||
              (0x2e80..0xa4cf).includes?(code) || (0xac00..0xd7a3).includes?(code) ||
              (0xf900..0xfaff).includes?(code) || (0xfe10..0xfe19).includes?(code) ||
              (0xfe30..0xfe6f).includes?(code) || (0xff00..0xff60).includes?(code) ||
              (0xffe0..0xffe6).includes?(code) || (0x1f300..0x1faff).includes?(code) ||
              (0x20000..0x3fffd).includes?(code)
  1
end
