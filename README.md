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

## Widgets

The initial widget set is intentionally small and general-purpose:

- `Text`: multiline, ANSI-aware text, wrapping and alignment.
- `Divider` and `Spacer`: structural layout elements.
- `Row` and `Column`: horizontal and vertical layout with gaps and flex children.
- `Panel`: optional border, title and inner padding.
- `Viewport`: streaming-friendly scrollable text with follow-tail behavior.
- `List`: selectable items with automatic selection visibility.
- `StatusBar`: left/right status labels.

Widgets render into a testable `TUI::Canvas`; they do not write directly to the
terminal. An application can therefore compose components, render them into an
in-memory frame, and test that frame without opening a terminal.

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

External updates should call `app.invalidate` after changing a widget so the
application event loop redraws the view. Keep application-specific side effects
such as clipboard operations and tmux pane zoom in the callbacks that handle
their keymap actions.

## View ownership

A `TUI::Application` renders one root widget tree. The root can be replaced
with `app.root = another_widget`, but the library does not implement a view
stack, route table, workflow graph or inter-view transition policy.

That boundary is intentional:

- **tui** defines and renders an application's views.
- **interms** coordinates transitions between views and combines applications
  into meta-applications.

## Current scope

This is the first reusable foundation, not a full terminal protocol
implementation. It uses `stty` for raw input and terminal dimensions, and
supports common xterm arrow, page, home/end, Ctrl-navigation and Alt-key
sequences. ANSI width covers common combining, East Asian wide and emoji
ranges; it is an approximation rather than a complete Unicode grapheme-cluster
implementation.
