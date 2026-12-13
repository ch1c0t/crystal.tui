# crystal.tui

A small, composable terminal UI library for Crystal.

The library owns **views and terminal interaction**: widgets, layout, rendering,
scrollable content, selectable lists, key decoding, key bindings, redraws,
terminal resize handling and restoration of terminal state.

It deliberately does not own transitions between views. That belongs in a
higher-level coordinator such as [interms](https://github.com/ch1c0t/interms):
**tui makes applications; interms makes meta-applications.**

## Installation

Add the shard:

```yaml
dependencies:
  tui:
    github: ch1c0t/crystal.tui
    branch: main
```

Then require it:

```crystal
require "tui"
```

## A small application

```crystal
require "tui"

output = TUI::Viewport.new([
  "Build started",
  "Preparing packages",
  "Build complete"
])

layout = TUI::Column.new
layout.add(TUI::Panel.new(TUI::Text.new("Build output"), "Worker"))
layout.add(output, flex: 1)
layout.add(TUI::StatusBar.new("↑/↓ scroll", "q quit"))

keys = TUI::Keymap.new
keys.bind("Up", :scroll_up, description: "Scroll one line up")
keys.bind("Down", :scroll_down, description: "Scroll one line down")
keys.bind("PageUp", :page_up, description: "Scroll one page up")
keys.bind("PageDown", :page_down, description: "Scroll one page down")
keys.bind("q", :quit, description: "Quit")

app = TUI::Application.new(layout, keymap: keys)
app.on(:scroll_up) { output.scroll_up }
app.on(:scroll_down) { output.scroll_down }
app.on(:page_up) { output.page_up(10) }
app.on(:page_down) { output.page_down(10) }
app.on(:quit) { app.stop }
app.run
```

## Typed event queue

`TUI::Application` owns a `TUI::EventQueue`. Keyboard input, terminal
notifications, and application-defined events are published to this queue and
dispatched sequentially by the application loop.

Register handlers by event type:

```crystal
class BuildChunk
  getter text : String

  def initialize(@text : String)
  end
end

app = TUI::Application.new(layout)
app.on_event(BuildChunk) do |event|
  output.append(event.text)
end

# A worker, message-stream consumer, or another fiber can publish:
app.events.push(BuildChunk.new("packages ready\\n"))
```

Events may be classes or value types such as structs. The queue wraps each
published value internally, so application-defined event types do not have to
inherit from a TUI base class. Handlers match the exact type used to publish
the event. Multiple handlers for one type run in registration order.

Use `app.publish(event)` as a convenience, or access `app.events` when the
producer needs the queue directly. `push` returns `false` after closure.
Closing the queue drains events already published and then ends the dispatcher.
Unhandled event types can be observed with `app.on_unhandled_event`.

The keyboard reader publishes decoded `TUI::Key` values to the same queue.
The existing `Keymap` / `app.on(action)` API remains available: the
application's built-in key handler translates queued keys into actions.
Terminal resize notifications are also delivered through the event queue.

## Key bindings

Key names include `Up`, `Down`, `PageUp`, `PageDown`, `Home`, `End`,
`Ctrl+Up`, `Ctrl+Down`, `Alt+Up`, `Alt+Down`, `Ctrl+C`, `Enter`,
`Tab`, `Esc`, and ordinary characters.

`TUI::Keymap` maps keys to application-defined actions.
`TUI::Application#on` connects those actions to behavior. This keeps widget
behavior independent from key choices and user preferences. The keymap also
exposes labels and descriptions for help/status displays.

## Output-pane interaction

The primitive key reader and keymap cover the controls needed by an output
view. Bind actions to your own state transitions; the toolkit does not decide
what raw/stripped mode, list mode, zoom or clipboard actions mean:

```crystal
keys = TUI::Keymap.new
keys.bind("Up", :scroll_up, description: "Scroll one row up")
keys.bind("Down", :scroll_down, description: "Scroll one row down")
keys.bind("PageUp", :page_up, description: "Scroll one page up")
keys.bind("PageDown", :page_down, description: "Scroll one page down")
keys.bind("Left", :scroll_left, description: "Scroll horizontally left")
keys.bind("Right", :scroll_right, description: "Scroll horizontally right")
keys.bind("Home", :scroll_to_start, description: "Jump to the line start")
keys.bind("End", :scroll_to_end, description: "Jump to the line end")
keys.bind("Ctrl+Up", :select_previous, description: "Select previous output")
keys.bind("Ctrl+Down", :select_next, description: "Select next output")
keys.bind("Alt+K", :select_previous, description: "Select previous output")
keys.bind("Alt+J", :select_next, description: "Select next output")
keys.bind("Ctrl+G", :toggle_raw, description: "Toggle raw/stripped output")
keys.bind("Ctrl+L", :toggle_list, description: "Toggle available outputs")
keys.bind("Ctrl+W", :toggle_wrap, description: "Toggle wrap/no-wrap")
keys.bind("Alt+Z", :toggle_zoom, description: "Toggle tmux pane zoom")
keys.bind("Alt+Y", :yank_output, description: "Copy output")
keys.bind("Alt+Left", :scroll_left, description: "Scroll horizontally left")
keys.bind("Alt+Right", :scroll_right, description: "Scroll horizontally right")
keys.bind("Alt+Home", :scroll_to_start, description: "Jump to the line start")
keys.bind("Alt+End", :scroll_to_end, description: "Jump to the line end")
```

For streaming command output, call `viewport.append(chunk)`. Appended chunks
are joined when a chunk boundary splits a logical line. The viewport follows
the tail until the user scrolls away, and can switch between wrapped vertical
scrolling and unwrapped horizontal scrolling.

External updates should publish typed events rather than mutating widgets
from producer fibers. The application dispatches their handlers sequentially
and redraws after each handled event.

## View ownership

A `TUI::Application` renders one root widget tree. The root can be replaced
with `app.root = another_widget`, but the library does not implement a view
stack, route table, workflow graph or inter-view transition policy.

That boundary is intentional:

- **tui** defines and renders an application's views.
- **interms** coordinates transitions between views and combines applications
  into meta-applications.

## Current scope

This is a reusable foundation, not a full terminal protocol implementation.
It uses `stty` for raw input and terminal dimensions, and supports common
xterm arrow, page, home/end, Ctrl-navigation and Alt-key sequences. ANSI width
covers common combining, East Asian wide and emoji ranges; it is an
approximation rather than a complete Unicode grapheme-cluster implementation.
