require "./spec_helper"

describe TUI::ANSI do
  it "does not count ANSI styling as visible width" do
    TUI::ANSI.visible_width("\e[31mred\e[0m").should eq(3)
    TUI::ANSI.strip("\e[31mred\e[0m").should eq("red")
  end

  it "wraps wide text at terminal-cell boundaries" do
    TUI::ANSI.wrap("abcd界ef", 5).should eq(["abcd", "界ef"])
  end

  it "does not emit incomplete ANSI escape sequences" do
    TUI::ANSI.visible_width("hello\e[38;5;").should eq(5)
  end

  it "expands tabs and ignores non-text control characters" do
    TUI::ANSI.visible_width("a\tb").should eq(6)
    TUI::ANSI.strip("a\u0007b").should eq("ab")
  end

  it "extracts a horizontal window without corrupting styles" do
    TUI::ANSI.strip(TUI::ANSI.slice("0123456789", 5, 4)).should eq("5678")
    TUI::ANSI.slice("\e[31m012345\e[0m", 2, 3).should eq("\e[31m234\e[0m")
  end

  it "keeps combining characters in the same display cell" do
    TUI::ANSI.visible_width("é").should eq(1)
    canvas = TUI::Canvas.new(4, 1)
    TUI::Text.new("é").render(canvas, TUI::Rect.new(0, 0, 4, 1))
    TUI::ANSI.strip(canvas.line(0)).should contain("é")
  end
end

describe TUI do
  it "renders text into a fixed-width canvas" do
    canvas = TUI::Canvas.new(8, 2)
    TUI::Text.new("hello world", wrap: false).render(canvas, TUI::Rect.new(0, 0, 8, 2))
    TUI::ANSI.strip(canvas.line(0)).rstrip.should eq("hello wo")
  end

  it "allocates remaining column height to a flexible viewport" do
    viewport = TUI::Viewport.new(["one", "two", "three"])
    column = TUI::Column.new
    column.add(TUI::Text.new("header", wrap: false))
    column.add(viewport, flex: 1)
    column.add(TUI::StatusBar.new("left", "right"))

    canvas = TUI::Canvas.new(20, 5)
    column.render(canvas, TUI::Rect.new(0, 0, 20, 5))
    TUI::ANSI.strip(canvas.line(0)).should contain("header")
    TUI::ANSI.strip(canvas.line(4)).should contain("left")
  end

  it "keeps a viewport at its tail until the user scrolls up" do
    viewport = TUI::Viewport.new(["one", "two", "three"])
    initial = TUI::Canvas.new(10, 2)
    viewport.render(initial, TUI::Rect.new(0, 0, 10, 2))
    viewport.scroll_up(1).should be_true
    viewport.append("\nfour\n")
    viewport.offset.should eq(2)
    viewport.to_bottom
    viewport.append("five")
    viewport.offset.should eq(0)
  end

  it "joins streamed chunks that split a logical line" do
    viewport = TUI::Viewport.new
    viewport.append("build ")
    viewport.append("started\npackage")
    viewport.append("s ready\n")
    viewport.line_count.should eq(2)
    canvas = TUI::Canvas.new(24, 2)
    viewport.render(canvas, TUI::Rect.new(0, 0, 24, 2))
    TUI::ANSI.strip(canvas.line(0)).rstrip.should eq("build started")
    TUI::ANSI.strip(canvas.line(1)).rstrip.should eq("packages ready")
  end

  it "scrolls wrapped screen rows and supports horizontal no-wrap mode" do
    viewport = TUI::Viewport.new(["abcdefghijkl", "second"])
    canvas = TUI::Canvas.new(5, 2)
    viewport.render(canvas, TUI::Rect.new(0, 0, 5, 2))
    viewport.rendered_row_count.should eq(5)
    viewport.scroll_up(1).should be_true
    viewport.toggle_wrap.should be_false
    viewport.scroll_to_end.should be_true
    shifted = TUI::Canvas.new(5, 2)
    viewport.render(shifted, TUI::Rect.new(0, 0, 5, 2))
    TUI::ANSI.strip(shifted.line(0)).should eq("hijkl")
  end

  it "keeps list selection visible and supports movement" do
    list = TUI::List.new(["one", "two", "three"])
    list.move_selection(2).should be_true
    list.selected_item.should eq("three")
    canvas = TUI::Canvas.new(10, 2)
    list.render(canvas, TUI::Rect.new(0, 0, 10, 2))
    TUI::ANSI.strip(canvas.line(1)).should contain("three")
  end

  it "distinguishes intentional trailing spaces from unused canvas cells" do
    canvas = TUI::Canvas.new(12, 1)
    canvas.write(0, 0, "ready ")
    canvas.line(0).size.should eq(12)
    canvas.content_line(0).should eq("ready ")
  end

  it "renders a panel border and title" do
    canvas = TUI::Canvas.new(12, 3)
    TUI::Panel.new(TUI::Text.new("x"), "Title").render(canvas, TUI::Rect.new(0, 0, 12, 3))
    canvas.line(0).should contain("Title")
    canvas.line(2).should contain("└")
  end
end

describe TUI::KeyReader do
  it "decodes navigation and modifier sequences" do
    reader = TUI::KeyReader.new(IO::Memory.new("\e[1;5A"))
    reader.read.not_nil!.name.should eq("Ctrl+Up")
  end

  it "decodes control characters used by output view keymaps" do
    reader = TUI::KeyReader.new(IO::Memory.new("\u0007"))
    reader.read.not_nil!.name.should eq("Ctrl+G")
  end

  it "decodes Alt+Home and Alt+End" do
    home = TUI::KeyReader.new(IO::Memory.new("\e[1;3H"))
    ending = TUI::KeyReader.new(IO::Memory.new("\e[1;3F"))
    home.read.not_nil!.name.should eq("Alt+Home")
    ending.read.not_nil!.name.should eq("Alt+End")
  end
end

describe TUI::Keymap do
  it "maps keys to actions and exposes discoverable help" do
    keymap = TUI::Keymap.new
    keymap.bind("Ctrl+Up", :previous, description: "Select previous item")
    keymap.action_for("Ctrl+Up").should eq(:previous)
    keymap.binding_for("Ctrl+Up").not_nil!.label.should eq("Ctrl+Up")
    keymap.help_text.should contain("Select previous item")
    keymap.unbind("Ctrl+Up").should be_true
    keymap.action_for("Ctrl+Up").should be_nil
  end

  it "dispatches bound actions through the application" do
    keymap = TUI::Keymap.new.bind("j", :next)
    called = false
    app = TUI::Application.new(TUI::Text.new("view"), keymap: keymap)
    app.on(:next) { called = true }
    app.handle(TUI::Key.new("j")).should be_true
    called.should be_true
  end
end


struct SampleEvent
  getter value : Int32

  def initialize(@value : Int32)
  end
end

describe TUI::EventQueue do

  it "dispatches heterogeneous value types to typed handlers" do
    events = TUI::EventQueue.new
    received = [] of String

    events.on(String) { |value| received << "string:#{value}" }
    events.on(SampleEvent) { |event| received << "sample:#{event.value}" }

    events.push("hello").should be_true
    events.push(SampleEvent.new(42)).should be_true
    events.size.should eq(2)

    events.dispatch_next.should be_true
    events.dispatch_next.should be_true
    received.should eq(["string:hello", "sample:42"])
  end

  it "calls multiple handlers in registration order" do
    events = TUI::EventQueue.new
    received = [] of String

    events.on(String) { |_| received << "first" }
    events.on(String) { |_| received << "second" }
    events.push("event")

    events.dispatch_next.should be_true
    received.should eq(["first", "second"])
  end

  it "reports unhandled event types" do
    events = TUI::EventQueue.new
    unhandled = [] of String
    events.on_unhandled { |type_name| unhandled << type_name }

    events.push(123)
    events.dispatch_next.should be_false
    unhandled.should eq(["Int32"])
  end

  it "drains pending events after close and rejects later pushes" do
    events = TUI::EventQueue.new
    received = [] of String
    events.on(String) { |value| received << value }

    events.push("pending").should be_true
    events.close
    events.closed?.should be_true
    events.push("late").should be_false

    events.dispatch_next.should be_true
    expect_raises(Queue::ClosedError) { events.dispatch_next }
    received.should eq(["pending"])
  end
end

describe TUI::Application do
  it "routes queued keyboard and application events through typed handlers" do
    keymap = TUI::Keymap.new.bind("j", :next)
    called = false
    custom_keys = [] of String
    custom_events = [] of Int32
    app = TUI::Application.new(TUI::Text.new("view"), keymap: keymap)

    app.on(:next) { called = true }
    app.on_event(TUI::Key) { |key| custom_keys << key.name }
    app.on_event(Int32) { |value| custom_events << value }

    app.publish(TUI::Key.new("j")).should be_true
    app.publish(7).should be_true
    app.events.dispatch_next.should be_true
    app.events.dispatch_next.should be_true

    called.should be_true
    custom_keys.should eq(["j"])
    custom_events.should eq([7])
  end

  it "keeps direct key handling compatible with the keymap API" do
    keymap = TUI::Keymap.new.bind("j", :next)
    called = false
    app = TUI::Application.new(TUI::Text.new("view"), keymap: keymap)
    app.on(:next) { called = true }

    app.handle(TUI::Key.new("j")).should be_true
    called.should be_true
  end
end


describe TUI::ANSI do
  it "does not treat zero-valued true-colour channels as SGR resets" do
    colored = "\e[1;38;2;255;0;0mred\e[0m"
    TUI::ANSI.wrap(colored, 3).should eq([
      "\e[1;38;2;255;0;0mred\e[0m",
    ])

    canvas = TUI::Canvas.new(6, 1)
    canvas.write(0, 0, colored)
    canvas.content_line(0).should eq(colored)
  end

  it "preserves a style following a compound SGR reset when wrapping" do
    wrapped = TUI::ANSI.wrap("\e[0;32mABCDEFGHIJ\e[0m", 6)
    wrapped.should eq(["\e[0;32mABCDEF\e[0m", "\e[0;32mGHIJ\e[0m"])
  end

  it "preserves a style following a compound SGR reset in the canvas" do
    canvas = TUI::Canvas.new(10, 1)
    canvas.write(0, 0, "\e[0;32mgreen\e[0m")
    canvas.line(0).rstrip.should eq("\e[0;32mgreen\e[0m")
  end
end

describe TUI::Viewport do
  it "reports the logical lines visible after wrapping and scrolling" do
    viewport = TUI::Viewport.new(["first line", "second", "third"])
    canvas = TUI::Canvas.new(6, 2)
    viewport.render(canvas, TUI::Rect.new(0, 0, 6, 2))
    viewport.visible_line_range.should eq({2, 3})

    viewport.scroll_up(1)
    viewport.render(canvas, TUI::Rect.new(0, 0, 6, 2))
    viewport.visible_line_range.should eq({1, 2})
  end
end
