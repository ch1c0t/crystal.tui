require "../tui"

case ARGV[0]?
when "-v", "version", "--version"
  puts TUI::VERSION
when "-h", "help", "--help", nil
  puts "crystal.tui — a composable terminal UI library"
  puts
  puts "Use it from a Crystal application:"
  puts "  require \"tui\""
  puts
  puts "See README.md for widgets, key bindings and application lifecycle."
else
  STDERR.puts "Unknown command: #{ARGV[0]}"
  STDERR.puts "Run crystal.tui --help for usage."
  exit 1
end
