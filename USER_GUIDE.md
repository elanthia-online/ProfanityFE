# ProfanityFE User Guide

ProfanityFE is a curses-based terminal frontend for DragonRealms, a text-based
MUD. It connects to a local game proxy (such as Lich) and provides a
configurable multi-window interface with color highlighting, key bindings,
scrollable text buffers, progress bars, countdown timers, and more -- all
running inside a standard terminal emulator.

**Version:** 1.1.1 <!-- x-release-please-version -->

---

## Table of Contents

1. [Getting Started](#1-getting-started)
2. [Settings File](#2-settings-file)
3. [Layouts](#3-layouts)
4. [Key Bindings](#4-key-bindings)
5. [Highlights](#5-highlights)
6. [Gag Patterns](#6-gag-patterns)
7. [Dot-Commands](#7-dot-commands)
8. [Color System](#8-color-system)
9. [Window Scrolling](#9-window-scrolling)
10. [Tab Management](#10-tab-management)
11. [Stream Routing](#11-stream-routing)
12. [Link Display](#12-link-display)
13. [Mouse Scroll Wheel](#13-mouse-scroll-wheel)
14. [Autocomplete](#14-autocomplete)
15. [Process Title](#15-process-title)
16. [Tips and Troubleshooting](#16-tips-and-troubleshooting)
17. [Sample Login Script](#17-sample-login-script)

---

## 1. Getting Started

### Dependencies

- **Ruby** 4.0.5 or later (4.0.10 recommended; on 4.0.0 to 4.0.9 the client warns at
  startup about security bugs that Ruby fixed on 2026-11-18)
- **Bundler** -- install gems with `bundle install` (handles curses, rexml, rspec)
- A terminal emulator that supports at least 256 colors (iTerm2, kitty,
  gnome-terminal, etc.)
- A local game proxy (Lich or similar) listening on a TCP port

### Installation

```bash
git clone https://github.com/elanthia-online/ProfanityFE.git
cd ProfanityFE
bundle install
```

### Launching

Start ProfanityFE by pointing it at the port your game proxy is listening on:

```bash
ruby profanity.rb --port=8000 --char=Mahtra
```

ProfanityFE connects to `127.0.0.1` on the specified port.

### Command-Line Flags

| Flag | Default | Description |
|------|---------|-------------|
| `--port=<port>` | `8000` | TCP port to connect to on localhost |
| `--char=<name>` | -- | Character name (for log file and process title); a name, so it can't contain `/` or `\` |
| `--config=<name>` | same as `--char` | Config name to load (use when multiple characters share one config); like `--char`, it can't contain `/` or `\` |
| `--template=<file>` | -- | Template filename from `templates/` subfolder (looked up as typed, then lowercased) |
| `--no-status` | off | Disable process title updates |
| `--links` | off | Enable in-game link highlighting |
| `--speech-ts` | off | Add timestamps to speech, familiar, and thought windows |
| `--room-window-only` | off | Do not echo room data to the story window (show only in room window) |
| `--rich-stream` | off | Tell Lich that Profanity reads DragonRealms' rich stream, so Lich sends it unchanged (needs a Lich that reads `SET_FRONTEND_CAPS`; see [The rich stream and `--rich-stream`](#the-rich-stream-and---rich-stream)) |
| `--remote-url` | off | Display LaunchURLs as text instead of opening browser (for SSH/remote sessions) |
| `--log-gags` | off | Write every gagged line to the log in full (see [Gag Patterns](#6-gag-patterns)) |
| `--default-color-id=<id>` | `7` | Curses color ID for the default foreground color (`-1`: the terminal's own, with `--use-default-colors`) |
| `--default-background-color-id=<id>` | `0` | Curses color ID for the default background color (`-1`: the terminal's own, with `--use-default-colors`) |
| `--custom-colors=<on\|off\|yes\|no>` | auto-detected | Force custom color mode on or off |
| `--use-default-colors` | off | Call `Curses.use_default_colors` for transparent background support |
| `--log-file=<path>` | see below | Full path for the log file (overrides --log-dir and --char) |
| `--log-dir=<dir>` | see below | Directory for the log file |
| `--profile` | off | Log boot timing breakdown to the log file (for startup performance debugging) |
| `--game=<code>` | both games | Apply only this game's rules for death, logon, stun and spell-window lines: `DR` or `GS` (any case; Lich's codes such as `DRF` or `GS4` also work). Without it, both games' rules run, DragonRealms first |
| `--help` / `-h` / `-?` | -- | Print usage and exit |

> **Note:** `--settings-file=<path>` is still supported as a hidden override
> that bypasses the normal config resolution order (see
> [Settings File](#2-settings-file)).

#### Examples

```bash
# Typical launch: connect on port 8000 as character Mahtra
ruby profanity.rb --port=8000 --char=Mahtra

# Connect on port 8010 with link highlighting enabled
ruby profanity.rb --port=8010 --char=Navesi --links

# Force custom colors off (use nearest-match from 256-color palette)
ruby profanity.rb --port=8000 --char=Mahtra --custom-colors=off

# Transparent background (if your terminal supports it)
ruby profanity.rb --port=8000 --char=Mahtra --use-default-colors --default-color-id=-1 --default-background-color-id=-1

# Remote/SSH session (display URLs as text instead of launching)
ruby profanity.rb --port=8000 --char=Mahtra --remote-url

# Log to a specific file (overrides --char default)
ruby profanity.rb --port=8000 --char=Mahtra --log-file=~/logs/mahtra.log

# Disable process title updates
ruby profanity.rb --port=8000 --char=Mahtra --no-status

# Ask a Lich that reads SET_FRONTEND_CAPS for the rich stream unchanged
ruby profanity.rb --port=8000 --char=Mahtra --rich-stream

# Multiple characters sharing one config (separate logs and process titles)
ruby profanity.rb --port=8000 --char=Mahtra                     # config: mahtra.xml, log: mahtra.log
ruby profanity.rb --port=8001 --char=Othchar --config=mahtra    # config: mahtra.xml, log: othchar.log
ruby profanity.rb --port=8002 --char=Thirdchar --config=mahtra  # config: mahtra.xml, log: thirdchar.log
```

---

## 2. Settings File

### Creating Your Settings File

ProfanityFE requires a settings XML file to run. **You must create this file
yourself** -- it is not generated automatically.

The `~/.profanity/` directory is created automatically on first run. This is
where your personal per-character configuration files live.

### Included Templates

The `templates/` subfolder contains example configurations you can use as
starting points. **Do not use them as-is** -- copy one and customize it for
your own character, terminal size, and preferences:

```bash
cp templates/mahtra.xml ~/.profanity/mychar.xml
```

Available templates:

| Template | Game | Description |
|----------|------|-------------|
| `default.xml` | DR | Full-featured DragonRealms layout with tabbed windows, room display, combat gags, and spell abbreviations. The recommended starting point for DR players. |
| `mahtra.xml` | DR | A real DR player's configuration — same as default.xml but serves as a named-character example. |
| `original.xml` | GS | Minimal GemStone IV baseline — simple 3-window layout with basic highlights. Good clean starting point for GS players. |
| `tysong.xml` | GS | GemStone IV 1080p template with character class highlighting (Empath, Wizard, Cleric, Ranger, Sorcerer name lists). |
| `eleazzar.xml` | GS | Advanced GemStone IV template requiring nerd fonts and the effectmon.lic script (targets are native). Three-column layout with buff/debuff panels. |
| `eleazzar_effect_window.xml` | GS | Advanced GemStone IV template requiring nerd fonts (effect timers and targets are native; no effectmon.lic or targetlist.lic needed). Three-column layout with buff/debuff panels. |

After copying, edit the file to suit your needs. At minimum you'll want to:
- Adjust the layout dimensions for your terminal size
- Customize highlight patterns for your character's guild and hunting areas
- Remove gag patterns for creatures you don't fight
- Add your own key bindings and macros

### Config Resolution Order

When you launch with `--char=<name>`, ProfanityFE searches for a settings file
in this order:

1. `~/.profanity/<charname>.xml` -- personal config (highest priority)
2. `templates/<charname>.xml` -- bundled with the app
3. `templates/default.xml` -- fallback

The first file found is used. This means you can start with a bundled template
and later override it by placing a customized copy in `~/.profanity/`.

The `--settings-file=<path>` flag still works as a direct override, bypassing
the resolution order entirely.

### Overall XML Structure

The settings file is a standard XML document. The root element is `<settings>`.
Inside it you place highlight rules, presets, key bindings, gag patterns,
perc-transforms, and one or more layouts.

A convenient pattern is to define XML entities at the top of the file for your
color palette so you can refer to colors by name throughout:

```xml
<!DOCTYPE highlight [
  <!ENTITY black   "000000">
  <!ENTITY red     "ff0000">
  <!ENTITY green   "00ff00">
  <!ENTITY yellow  "ffff00">
  <!ENTITY blue    "0000ff">
  <!ENTITY magenta "ff00ff">
  <!ENTITY cyan    "00ffff">
  <!ENTITY white   "ffffff">
  <!ENTITY grey    "808080">
  <!ENTITY orange  "ff8700">
]>

<settings>
  <!-- highlights, presets, keys, layouts, gags, perc-transforms go here -->
</settings>
```

### Hot-Reloading

Type `.reload` in the command line to hot-reload the settings file without
restarting. On reload, the following are refreshed:

- Highlights
- Key bindings
- Gag patterns (general and combat)
- Perc-transforms
- History size
- Duplicate suppression

Presets and layouts are **not** reloaded by `.reload` -- they are only read on
initial startup. To switch layouts at runtime, use `.layout <name>`.

---

## 3. Layouts

A layout defines the set of windows that appear on screen -- their positions,
sizes, and types. You can define multiple named layouts in your settings file
and switch between them at runtime.

### Defining a Layout

Each layout is wrapped in a `<layout>` element with a unique `id`. The layout
named `default` is loaded automatically at startup.

```xml
<layout id='default'>
  <!-- window definitions go here -->
</layout>

<layout id='combat'>
  <!-- an alternative layout optimized for combat -->
</layout>
```

Switch layouts at runtime with `.layout combat`.

### Layout Math Expressions

All positional and size attributes (`top`, `left`, `height`, `width`) accept
arithmetic expressions using two special tokens:

| Token | Meaning |
|-------|---------|
| `lines` | Current terminal height in rows |
| `cols` | Current terminal width in columns |

You can combine them with `+`, `-`, `*`, `/`, and parentheses:

| Expression | Meaning |
|------------|---------|
| `lines-2` | Two rows from the bottom |
| `cols/3` | One-third of terminal width |
| `(cols/3)*2` | Two-thirds of terminal width |
| `((cols/6)*5)+4` | Five-sixths of width plus 4 |

All expressions are evaluated as integers. `lines` and `cols` are names, so an
operator is needed between them and a number: write `2*lines`, not `2lines` or
`2 lines`, which are expressions that can't be worked out (see below).

Two functions keep a fixed size from running past the screen: `min(a, b)` is
the smaller of `a` and `b`, `max(a, b)` the larger. Each takes exactly two
arguments, and each argument is a whole expression, so calls nest and combine
with the operators:

| Expression | Meaning |
|------------|---------|
| `min(16, lines-19)` | 16 rows, or fewer on a terminal too short for 16 (ends 2 rows from the bottom when it starts at row 17) |
| `min(104, cols-1)` | 104 columns, but never past the right edge when it starts at column 1 |
| `max(1, cols/3-60)` | A third of the width minus 60, but at least 1 |
| `max(1, min(16, lines-19))` | Between 1 and 16 rows |
| `2*min(cols/3, 40)` | Calls work like numbers inside larger expressions |

A malformed call (`min(1)`, `min(1, 2, 3)`, `min(, 2)`, a missing `)`, a
name not followed by `(`, a name with no operator before it as in
`2min(30, 40)`) or a comma outside a call's arguments makes the expression 0
and shows a warning in the main window (and the log), once until the next
`.layout`; so does any other name (`MIN`, `abs`), and a name after a complete
expression or a number or `(` right after `lines` or `cols`, where an operator
is missing (`2 lines`, `lines 2`, `lines(2)`). Other text after a complete
expression is ignored: `10)` is 10, `2(3)` is 2 and `(lines)2` is `lines`.

A window whose top or left falls off the screen, or that gets no rows or
columns, isn't built when the layout loads. It is built as soon as the
terminal is large enough (on the next resize or `.resize`), where the layout
puts it and serving its streams, so a client started in a small terminal and
enlarged later shows the whole layout. If you haven't switched windows with
Tab and the current window is the first one the layout lists among the windows
already built, the layout's first text or tabbed window becomes the current
window once it is built, as in a client started at that size. That holds after
a `.layout` too, for a window it kept current. A current window you chose with
Tab, or one a `.layout` kept current while listing another built window before
it, stays current. Once built, a window stays when the terminal shrinks again.

### Window Types

Every window inside a layout is a `<window>` element with a `class` attribute
that determines its type. The following subsections document every window class.

---

#### 3.1 Text Window (`class='text'`)

A scrollable text buffer window. This is the primary window type for displaying
game output. Text windows have a 1-column scrollbar on the right edge.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'text'` |
| `top` | yes | Top row position (expression) |
| `left` | yes | Left column position (expression) |
| `height` | yes | Height in rows (expression) |
| `width` | yes | Width in columns (expression); 1 column is reserved for the scrollbar |
| `value` | yes | Comma-separated list of stream names to display in this window |
| `buffer-size` | no | Maximum game lines retained in the scroll buffer, however many rows each wraps to (default: `1000`) |
| `timestamp` | no | Set to `'true'` to append `[HH:MM]` timestamps to each line; leave it out or set `'false'` for none |

**Examples:**

```xml
<!-- Main game output window, top-left, taking 2/3 of the screen -->
<window class='text' top='0' left='0'
        height='lines-3' width='(cols/3)*2'
        value='main' buffer-size='1000'/>

<!-- Combat window in the upper right -->
<window class='text' top='0' left='((cols/3)*2)+1'
        height='20' width='cols/3'
        value='combat,assess' buffer-size='100'/>

<!-- Chat window with timestamps -->
<window class='text' top='20' left='((cols/3)*2)+1'
        height='10' width='cols/3'
        value='lnet,thoughts,voln' buffer-size='500' timestamp='true'/>
```

Multiple streams can be routed to the same text window by listing them in the
`value` attribute separated by commas. The stream names correspond to game
protocol stream IDs (see [Stream Routing](#11-stream-routing)).

---

#### 3.2 Tabbed Text Window (`class='tabbed'`)

A multi-tab text window. Multiple named text buffers share one display area.
A tab bar at the top shows all tabs, with an asterisk (`*`) marking background
tabs that have received new content since you last viewed them.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'tabbed'` |
| `top` | yes | Top row position (expression) |
| `left` | yes | Left column position (expression) |
| `height` | yes | Height in rows (expression); 1 row is reserved for the tab bar (a 1-row tabbed window shows only its tab bar) |
| `width` | yes | Width in columns (expression); 1 column reserved for scrollbar |
| `tabs` or `value` | yes | Comma-separated list of tab names (and stream names to route) |
| `buffer-size` | no | Maximum game lines per tab buffer, however many rows each wraps to (default: `1000`) |
| `timestamp` | no | Set to `'true'` to append timestamps; leave it out or set `'false'` for none |

Each tab name listed in `tabs` (or `value`) becomes both a tab and a stream
routing target. The first tab listed becomes the initially active tab.

**Example:**

```xml
<!-- A tabbed window with main game, combat, and chat tabs -->
<window class='tabbed' top='0' left='0'
        height='lines-3' width='(cols/3)*2'
        tabs='main,combat,thoughts' buffer-size='1000'/>
```

With this configuration:
- Game text for the `main` stream goes to the "main" tab
- Combat text goes to the "combat" tab
- Thoughts/chat goes to the "thoughts" tab
- The tab bar at the top displays: ` 1:main | 2:combat | 3:thoughts `
- Background tabs with unread content show: ` 2:combat* `

See [Tab Management](#10-tab-management) for how to switch tabs.

---

#### 3.3 Indicator Window (`class='indicator'`)

A small single-line status indicator. The label text changes color based on
a boolean or integer state value. Used for compass directions, hand contents,
spell prepared, stunned/bleeding status, and more.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'indicator'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height (typically `1`) |
| `width` | yes | Width in columns |
| `value` | depends | The indicator data source (see table below) |
| `label` | no | Static label text to display (default: `'*'`) |
| `fg` | no | Comma-separated foreground colors for each state (default: `'444444,ffff00'`) |
| `bg` | no | Comma-separated background colors for each state (use `nil` for transparent) |

The `fg` and `bg` arrays are indexed by state. For boolean indicators, index 0
is the "off" state and index 1 is the "on" state. For integer indicators (like
injury levels), each index corresponds to the severity level.

**Valid `value` names for indicators:**

| Value | What it shows |
|-------|---------------|
| `stunned` | Whether you are stunned |
| `bleeding` | Whether you are bleeding |
| `kneeling` | Whether you are kneeling |
| `prone` | Whether you are prone |
| `sitting` | Whether you are sitting |
| `hidden` | Whether you are hidden |
| `dead` | Whether you are dead |
| `joined` | Whether you are in a group |
| `webbed` | Whether you are webbed |
| `left` | Item in your left hand |
| `right` | Item in your right hand |
| `spell` | Currently prepared spell |
| `prompt` | The game prompt (e.g., `H>`) |
| `compass:n` | North exit available (also: `ne`, `e`, `se`, `s`, `sw`, `w`, `nw`, `up`, `down`, `out`). When Lich identifies as the Saga client, DragonRealms sends no compass directions, so the room's exits ("Obvious paths" or "Obvious exits") light it |
| `nsys` | Nerve damage level (integer 0-3) |
| `head`, `neck`, `chest`, `abdomen`, `back`, `leftArm`, `rightArm`, `leftLeg`, `rightLeg`, `leftEye`, `rightEye`, `leftHand` | Body part injury level (integer 0-6) |
| `room players` | Names of other players in the room |

**Examples:**

```xml
<!-- Stun indicator -->
<window class='indicator' top='lines-1' left='0'
        height='1' width='4'
        label='STUN' value='stunned'
        fg='000000,ffff00'/>

<!-- Bleeding indicator with red background when active -->
<window class='indicator' top='lines-1' left='5'
        height='1' width='3'
        label='BLD' value='bleeding'
        fg='000000,ff0000' bg='nil,ff0000'/>

<!-- Left hand contents -->
<window class='indicator' top='lines-1' left='10'
        height='1' width='20'
        label=' ' value='left'
        fg='ffffff,ff00ff'/>

<!-- Right hand contents -->
<window class='indicator' top='lines-1' left='32'
        height='1' width='20'
        label=' ' value='right'
        fg='ffffff,ff00ff'/>

<!-- Prepared spell -->
<window class='indicator' top='lines-1' left='54'
        height='1' width='25'
        label=' ' value='spell'
        fg='ffffff,ff00ff'/>

<!-- Compass direction (north) -->
<window class='indicator' top='lines-1' left='80'
        height='1' width='2'
        label='N' value='compass:n'
        fg='444444,00ff00'/>

<!-- Room players indicator -->
<window class='indicator' top='lines-3' left='0'
        height='1' width='cols/2'
        label=' ' value='room players'
        fg='808080,00ffff'/>

<!-- Nerve damage indicator (multi-level: 0=none, 1=slurred, 2=spasms, 3=severe) -->
<window class='indicator' top='lines-1' left='90'
        height='1' width='4'
        label='NSYS' value='nsys'
        fg='444444,ffff00,ff8700,ff0000'/>

<!-- Prompt indicator (dynamic label) -->
<window class='indicator' top='lines-2' left='0'
        height='1' width='3'
        label='>' value='prompt'
        fg='ffffff'/>
```

---

#### 3.4 Progress Window (`class='progress'`)

A single-row progress bar for health, mana, stamina, concentration, spirit,
stance, and mind state. The filled portion is proportional to the current
value.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'progress'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height (typically `1`) |
| `width` | yes | Width in columns |
| `value` | yes | The progress data source (see table below) |
| `label` | no | Text label at the left of the bar (default: empty) |
| `fg` | no | Comma-separated foreground colors for bar regions |
| `bg` | no | Comma-separated background colors for bar regions |

**Color array positions:**

| Index | Region |
|-------|--------|
| 0 | Filled (left) portion of the bar |
| 1 | Middle transition cell |
| 2 | Unfilled (right) portion of the bar |
| 3 | Color when value is zero |

**Valid `value` names for progress bars:**

| Value | What it tracks |
|-------|----------------|
| `health` | Health percentage |
| `mana` | Mana percentage |
| `stamina` | Stamina percentage |
| `concentration` | Concentration percentage |
| `spirit` | Spirit percentage |
| `stance` | Stance percentage (0-100) |
| `mind` | Mind state (overall learning, 0-110, where 110 = saturated) |

**Examples:**

```xml
<!-- Health bar: red fill, dark background -->
<window class='progress' top='lines-1' left='0'
        height='1' width='8'
        label='HP' value='health'
        fg='ff0000,ff0000,ff0000' bg='000000'/>

<!-- Mana bar: blue fill -->
<window class='progress' top='lines-1' left='9'
        height='1' width='8'
        label='MP' value='mana'
        fg='0000ff,0000ff,0000ff' bg='000000'/>

<!-- Stamina bar: white fill -->
<window class='progress' top='lines-1' left='18'
        height='1' width='8'
        label='ST' value='stamina'
        fg='ffffff,ffffff,ffffff' bg='000000'/>

<!-- Concentration bar: green fill -->
<window class='progress' top='lines-1' left='27'
        height='1' width='8'
        label='CN' value='concentration'
        fg='00ff00,00ff00,00ff00' bg='000000'/>

<!-- Spirit bar: cyan fill -->
<window class='progress' top='lines-1' left='36'
        height='1' width='8'
        label='SP' value='spirit'
        fg='00ffff,00ffff,00ffff' bg='000000'/>

<!-- Stance bar with label and transition color -->
<window class='progress' top='lines-1' left='45'
        height='1' width='10'
        label='Stance:' value='stance'
        fg='00ff00,ffff00,ff0000' bg='004400,444400,440000'/>

<!-- Mind state bar (saturated at 110) -->
<window class='progress' top='lines-1' left='56'
        height='1' width='8'
        label='Mind' value='mind'
        fg='ffffff,ffffff,ffffff,ff0000' bg='0000aa,000055,000000,440000'/>
```

**Arbitrary Progress Bars (`arbProgress`):**

Scripts can create custom progress bars by sending `arbProgress` XML to the
game stream. These bars reuse existing progress windows by matching the `id`
attribute. Labels and colors can be overridden dynamically per update.

```xml
<arbProgress id='spellactive' max='250' current='160' label='WaterWalking' colors='1589FF,000000'</arbProgress>
```

| Attribute | Required | Description |
|-----------|----------|-------------|
| `id` | yes | Matches a `value` on a `progress` window |
| `max` | yes | Maximum value for the bar |
| `current` | yes | Current value (clamped to max) |
| `label` | no | Override the bar's label text |
| `colors` | no | Override colors as `bg,fg` (hex, comma-separated) |

To use an arbitrary progress bar, define a progress window with a matching
`value` in your template:

```xml
<window class='progress' top='5' left='0' height='1' width='20'
        value='spellactive' label='Spell' fg='1589ff' bg='000000'/>
```

---

#### 3.5 Countdown Window (`class='countdown'`)

Displays a countdown timer for roundtime, casttime, and stun duration. The bar
shrinks as the timer ticks down. Casttime is shown as a secondary overlay
(different color) on the roundtime bar.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'countdown'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height (typically `1`) |
| `width` | yes | Width in columns |
| `value` | yes | The countdown source (see table below) |
| `label` | no | Text label at the left of the bar (default: empty) |
| `fg` | no | Comma-separated foreground colors for bar regions |
| `bg` | no | Comma-separated background colors for bar regions |

**Color array positions:**

| Index | Region |
|-------|--------|
| 0 | Idle state (no active countdown) |
| 1 | Primary countdown fill (roundtime / stun) |
| 2 | Secondary countdown fill (casttime) |
| 3 | Background (remaining unfilled portion) |

**Valid `value` names:**

| Value | What it tracks |
|-------|----------------|
| `roundtime` | Roundtime and casttime timers (combined) |
| `stunned` | Stun duration countdown |

**Examples:**

```xml
<!-- Roundtime/casttime countdown bar -->
<window class='countdown' top='lines-1' left='0'
        height='1' width='10'
        label='RT:' value='roundtime'
        fg='ffffff,ffffff,ffffff,ffffff'
        bg='nil,0000ff,ffff00,nil'/>

<!-- Stun countdown -->
<window class='countdown' top='lines-1' left='12'
        height='1' width='8'
        label='Stun:' value='stunned'
        fg='ffffff,ffffff,ffffff,ffffff'
        bg='nil,ff0000,ff8700,nil'/>
```

When the roundtime timer is active, the bar fills from left to right with the
primary color (bg index 1). If a casttime is also running, the portion beyond
the roundtime uses the secondary color (bg index 2). When both timers reach
zero, the bar shows the idle color (index 0).

---

#### 3.6 Room Window (`class='room'`)

A dedicated window for room information: title, description, objects (with
creature highlighting), players, exits, room number, and string procs. The
room window assembles data from the game's room-related XML streams and
renders a complete room view.

DragonRealms sends a room twice when you move: as room components, then as
the lines the story window shows. The room window keeps what the components
sent for that room; the lines fill in only what the components left out (a
LOOK, which shows its own lines, brief mode, or a room sent without
components). The description is the exception: it follows DR's room
description setting, as the lines do. With descriptions off (`FLAG
DESCRIPTION OFF`), the room window shows none: on a move, on a LOOK, and
from the room view DR sends when you turn them off. A move that comes with
the components but none of the lines (DR sometimes leaves them out) still
shows the components' description. With descriptions on, the room window
shows the description again. An objects list the game cut short ("... and
some other stuff.") is replaced by the full list from the lines. When Lich
adds a room id to the room name (`;display roomid title`), the title row
shows it.

When Lich identifies as the Saga client, DragonRealms sends the room's lines
as one line, with each part (name, description, objects, players, exits)
marked. The story window shows each part on a line of its own, and the room
window reads them as it reads the lines above. That stream sends the
description whatever `FLAG DESCRIPTION` is set to, and so does Lich's rewrite of
it into the old layout. This is a confirmed DragonRealms game bug; GemStone
follows its setting. Until the game is fixed, Profanity works around it by
following the setting from the game's answers to it ("You will no longer see
room descriptions." / "You will now see room descriptions."): while it is off,
neither window shows a room description, as with the old stream. A view of
another room (see below) keeps its description: the game sends it there too
with the setting off. Until the game answers a change of the setting (after
Profanity starts), descriptions are shown.
A Lich that rewrites the rich stream for front ends that can't read it sends
the old lines instead, unless Profanity asks for the block (see
[The rich stream and `--rich-stream`](#the-rich-stream-and---rich-stream)).

A view of another room, such as the one a Moon Mage's Locate shows, goes to
the `familiar` window (or to the story window when the layout has none). It
doesn't change the room window, the terminal title or the room players
indicator. Profanity tells such a view apart by its room id when the room
name shows the game's (`FLAG SHOWROOMID ON` in DragonRealms), and otherwise by
its name: it names a room other than the one you last moved into, or, before
your first move since Profanity started, the one the LOOK Profanity sends
when it connects showed. Lich's `;display` room ids in the room name don't get
in the way. A view of a room with the same name as yours, or one that comes
before that first LOOK's, looks like a LOOK and fills the room window.

By default, room data is echoed to both the room window and the story window.
Pass `--room-window-only` to suppress room data from the story window.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'room'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height in rows |
| `width` | yes | Width in columns |
| `title-preset` | no | Preset color for the room title (default: `'roomName'`) |
| `desc-preset` | no | Preset color for the room description |
| `creatures-preset` | no | Preset color for creature names in objects (default: `'monsterbold'`) |
| `dead-preset` | no | Preset color for a dead creature in objects (default: `'creatureDead'`) |
| `sleeping-preset` | no | Preset color for a sleeping creature in objects (default: `'creatureSleeping'`) |
| `prone-preset` | no | Preset color for a prone creature in objects (default: `'creatureProne'`) |

To use a room window, you must also define the referenced presets. The room
title is shown in brackets, creatures in the objects list are highlighted with
the creatures preset, and exits ending with a bare colon get " none." appended.

**Example:**

```xml
<!-- Define the presets the room window references -->
<preset id='roomName' fg='00ff00'/>
<preset id='monsterbold' fg='ffff00'/>

<!-- Room window in the upper right -->
<window class='room' top='0' left='(cols/3)*2'
        height='12' width='cols/3'
        title-preset='roomName'
        desc-preset='roomDesc'
        creatures-preset='monsterbold'/>
```

---

#### 3.7 Experience Window (`class='exp'`)

Displays your skills with their ranks, percentages, and mindstates in a sorted
list. Highlight rules apply to the skill display, so you can color-code skills
by mindstate level.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'exp'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height in rows |
| `width` | yes | Width in columns (1 column reserved for padding) |

The `value` attribute is not needed -- the window is automatically wired to the
`exp` stream.

**Example:**

```xml
<window class='exp' top='0' left='(cols/3)*2'
        height='lines-5' width='cols/3'/>
```

Each skill is displayed in the format: `  Skill Name:  1234 56%  [12/34]`

---

#### 3.8 Perc Window (`class='percWindow'`)

Displays your active spells and effects, sorted by remaining duration (longest
first). Spell names are automatically abbreviated using a built-in lookup table
to fit narrow windows.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'percWindow'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height in rows |
| `width` | yes | Width in columns (1 column reserved for padding) |

The window is automatically wired to the `percWindow` stream.

In some sessions where Lich identifies as the Saga client (it depends on the
Lich build), the spell list comes in the `percWindow` stream only once, at login.
After that each refresh clears the window and the spell lines come as plain
text. When that happens, up to the next prompt, Profanity puts each
line shaped like a spell line (a name with no period or colon, two spaces,
then something in parentheses: `Bless  (OM)`, `Ease Burden  (12 roisaen)`) in
this window. Other lines that arrive between them stay in the story window.

**Example:**

```xml
<!-- Active spells sidebar -->
<window class='percWindow' top='0' left='((cols/6)*5)+4'
        height='17' width='cols/6'/>
```

Spells are sorted by a duration weight:
- Percentage-based effects (e.g., `50%`): weight 3000 (shown first)
- `OM` (Osrel Meraud) effects: weight 2000
- Cyclic spells: weight 1500
- Duration spells: sorted by remaining roisaen
- `Fading` effects: weight 0 (shown last)

---

#### 3.9 Effects Window (`class='effects'`)

Shows your character's active effects as live countdown bars. Each effect gets
one row: its name on the left, the remaining time as `HH:MM:SS` on the right,
and a fill bar behind the row showing the fraction of its duration that is
left. The window is populated natively from the game's own `<dialogData>`
effect blocks (Active Spells, Buffs, Debuffs, Cooldowns) -- no external script
is required. It replaces the old `effectmon.lic` approach.

Rows switch to warning colors during the final minute (60 seconds or less) and
to "ending" colors once time is up. An effect with no expiry shows `Indef`.

**Categories and order:**

Effects are grouped into categories, drawn top to bottom in this fixed order:
**Debuffs, Cooldowns, Buffs, Custom, Spells**.

- Each *enabled* category always shows a header row (for example
  `── Debuffs ──── 0`), even when it has no effects.
- Within a category, effects stay in the order the game sends them, so related
  effects (such as a spell circle) stay grouped and rows do not jump around as
  timers tick.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'effects'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height in rows |
| `width` | yes | Width in columns |
| `value` | no | Registry key (default `'effects'`). A window with the same key in the previous layout is reused, keeping its effects and chosen categories |
| `categories` | no | Comma-separated list of categories to show initially, from: `spells`, `buffs`, `debuffs`, `cooldowns`, `custom`. Default: all of them |
| `fg` / `bg` | no | Colors of ordinary rows as `'filled,empty'` (filled part of the bar, empty part). A value left out keeps the default |
| `warn_fg` / `warn_bg` | no | Colors for an effect with 60 seconds or less left |
| `end_fg` / `end_bg` | no | Colors for an effect whose time is up |

**Example:**

```xml
<!-- Effects sidebar: all categories, default colors -->
<window class='effects' top='0' left='160' height='lines-1' width='30'
        value='effects' categories='spells,buffs,debuffs,cooldowns,custom'/>
```

##### Choosing categories at runtime: `.effects`

The `.effects` command controls which categories are visible while you play:

- `.effects` with no argument prints which categories are currently shown.
- `.effects <category...>` toggles one or more categories on or off (space or
  comma separated, case-insensitive). Valid names: `spells`, `buffs`,
  `debuffs`, `cooldowns`, `custom`.

```
.effects
.effects debuffs cooldowns
.effects custom
```

Your choices are saved between sessions (in `~/.profanity/settings.json`).

> **Saved choices override the layout.** `categories=` in the layout sets only
> the *initial* categories. Once you change them with `.effects`, your choice
> is saved under the key `EFFECTS_CATEGORIES` (per window `value`, default
> `effects`, in the single global `settings.json`) and **overrides** the
> layout's `categories=` on every later load -- so editing `categories=` in the
> XML appears to do nothing once a save exists. To go back to the layout's
> `categories=`, delete the `EFFECTS_CATEGORIES` entry (or just that window's
> key inside it) from `~/.profanity/settings.json`.

##### Custom per-effect colors: `<effectColor>`

Place `<effectColor>` child elements inside an effects `<window>` to color the
bars of specific effects differently from the window's default palette.

**Matchers** (a rule may combine several; **all** of them must match -- a
logical AND):

| Attribute | Description |
|-----------|-------------|
| `id` | Exact effect id, e.g. `id='401'` |
| `id_min` / `id_max` | Inclusive numeric id range; either bound may be left out. Non-numeric ids never match a range |
| `name` | The whole effect name, case-insensitive, e.g. `name='Strength'` |
| `name_pattern` | A regular expression searched anywhere in the name, case-insensitive, e.g. `name_pattern='Sign of .*'`. Use `^`...`$` to anchor |

**Colors:**

| Attribute | Description |
|-----------|-------------|
| `fg` | Filled-part color, same `'filled,empty'` convention as the window's palette attributes |
| `bg` | Background color(s), same `'filled,empty'` convention |

A single value (for example `fg='ffd700'`) colors only the **filled** part of
the bar. Give two values (`fg='ffd700,ffd700'`) to color the whole row.

**Behavior:**

- If several `<effectColor>` rules match one effect, the **first** one in
  document order wins.
- Warning (60 seconds or less) and ending (time is up) colors take precedence
  over a custom color, so an expiring effect still visibly warns.
- Indefinite effects can take a custom color.
- A malformed rule (bad regular expression, non-numeric bound, or no matcher)
  is ignored and logged; it is not fatal.

**Example:**

```xml
<window class='effects' top='0' left='160' height='lines-1' width='30'>
  <effectColor id='401' fg='ff0000' bg='550000,220000'/>
  <effectColor id_min='400' id_max='499' bg='00aaff,003344'/>
  <effectColor name='Strength' fg='ffd700'/>
  <effectColor name_pattern='Sign of .*' bg='884400,221100'/>
</window>
```

##### Custom timers from Lich scripts: `ProfanityCustom`

Lich scripts can push their own timers into the Effects Window's **Custom**
section (visible when the `custom` category is enabled; toggle it with
`.effects custom`). A script emits a `<dialogData id='ProfanityCustom'>` block
containing `<progressBar>` elements. The wire id is `ProfanityCustom` so it
does not clash with real game data, but the section is displayed as "Custom".

**`<progressBar>` attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `id` | yes | Unique key for the timer. A bar without an id is dropped |
| `text` | no | Display name (entity-decoded). Falls back to the id if missing or blank |
| `time` | no | Remaining time as `HH:MM:SS`; the bar counts down from there. Omit it for an indefinite timer (shown as `Indef`). Missing, `Indefinite`, or malformed values are treated as indefinite |
| `end_time` | no | A server epoch-seconds end time. Used instead of `time` when it is a plain number |
| `value` | no | Bar fill as a percent, 0-100 (default 100). It does not change as the countdown runs; at the default 100 the bar is always full |
| `clear` | no | `clear='t'` on a single `<progressBar id='X' clear='t'/>` removes that one timer |

`clear='t'` on the `<dialogData id='ProfanityCustom' clear='t'>` block itself
removes **all** custom timers.

**Behavior:**

- Custom timers are *sticky*: they persist until they expire (the time runs
  out) or are cleared. A script only needs to emit a timer once; it does not
  need to keep re-sending it.
- Re-sending the same id updates that timer and keeps its position. Each
  update **replaces** the timer's name, time and fill -- it does not merge --
  so resend all of them: sending only `value` drops `time`, making the timer
  Indefinite.
- A timer disappears from the display automatically when it reaches 0.
- Escape XML special characters in names (`&amp;`, `&apos;`, `&lt;`).

**Examples (Ruby / Lich).** Scripts emit raw XML to the client; the usual call
is `_respond`:

```ruby
# Add/update a timer (sticks until it expires or is cleared):
_respond "<dialogData id='ProfanityCustom'><progressBar id='mytimer' text='My Timer' time='00:05:00'/></dialogData>"

# Several at once:
_respond "<dialogData id='ProfanityCustom'><progressBar id='a' text='A' time='00:10:00'/><progressBar id='b' text='B' time='00:02:00'/></dialogData>"

# Remove one timer:
_respond "<dialogData id='ProfanityCustom'><progressBar id='mytimer' clear='t'/></dialogData>"

# Remove all custom timers:
_respond "<dialogData id='ProfanityCustom' clear='t'></dialogData>"
```

---

#### 3.10 Targets Window (`class='targets'`)

Shows the creatures you can fight, one per row: the current target
underlined, each creature's state in brackets (`[stu]` for stunned, `[sle]`
sleeping, `[pro]` prone, `[dea]` dead...), and, if you want, how much health it
has left. The window is filled natively from the game's own data, so no
external script is needed. It replaces `targetlist.lic`, and unlike that
script it doesn't borrow (or clear) the `combat` stream.

- **GemStone IV:** the list is the game's target list (the combat dialog's
  dropdown), in the game's order, with the current target first, keeping only
  the creatures in your room (the game resends the dropdown only when it
  changes, so it can still name creatures you left behind). Dead creatures
  still in the room come last. Each creature is named as the room names it,
  and its state and health come from the game's creature status. A
  creature's appendages (an arm, a tentacle) and animated objects are left
  out, as Lich's `GameObj.targets` leaves them out. The game sends its
  dropdown when its list first changes; until then (just after you log in)
  the window lists the room's hostile creatures, as for DragonRealms below,
  with no current target and no click command.
- **DragonRealms:** the game sends no target list, so the window lists the
  room's hostile creatures (the game marks each creature hostile or not, so
  town guards and shopkeepers are left out), the dead ones last. There is no
  current target, and clicking a name sends nothing. With
  `show-engagement='y'`, a creature engaged with you is marked `[eng]`, as of
  the room's last update (the game sends a creature's state with the room's
  objects).
  Without Lich as the Saga client the room's creatures carry no ids; the
  window still matches them to the game's hostile marks in order, and lists
  every bold creature when it can't.

Live targets are drawn in the `monsterbold` preset. A dead, sleeping or prone
target is drawn in that state's preset when it is defined, as in the room
window (`creatureDead`, `creatureSleeping`, `creatureProne`). With links on
(`.links`), clicking a target's name sends `target #id` (GemStone). A list
longer than the window ends in a `+N more` row (in `inline` layout, its last
row is cut and ends in `…`).

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'targets'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height in rows |
| `width` | yes | Width in columns |
| `value` | no | Registry key (default `'targets'`). A window with the same key in the previous layout is reused, keeping its list |
| `layout` | no | `list` (one target per row, the default) or `inline` (one comma-separated list, wrapped, as `targetlist.lic` showed it) |
| `show-health` | no | `y` to show the share of each target's health left (GemStone sends it) |
| `show-engagement` | no | `y` to mark a creature engaged with you as `[eng]` when it is in no other state (DragonRealms; as of the room's last update) |
| `creatures-preset` | no | Preset of a live target's name (default `monsterbold`) |
| `dead-preset` / `sleeping-preset` / `prone-preset` | no | Presets of a target in that state (defaults `creatureDead`, `creatureSleeping`, `creatureProne`) |
| `current-preset` | no | Preset of the current target's name, which is underlined either way (default: the target's own colors) |

**Example:**

```xml
<!-- Targets under the room window, with health -->
<window class='targets' top='12' left='0' height='6' width='44' show-health='y'/>
```

#### 3.11 Command Window (`class='command'`)

The single-line input area where you type commands. There must be exactly one
command window in each layout.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'command'` |
| `top` | yes | Top row position |
| `left` | yes | Left column position |
| `height` | yes | Height (typically `1`) |
| `width` | yes | Width in columns |

**Example:**

```xml
<!-- Command input at the bottom of the screen -->
<window class='command' top='lines-2' left='1'
        height='1' width='(cols/3)*2'/>
```

The command buffer supports horizontal scrolling when your input exceeds the
window width. It also supports command history (up/down arrows), word-level
cursor movement, and a kill ring (cut/paste).

The command line stays on top: where another window of the layout overlaps
the command window (or the `prompt` indicator beside it), as a fixed layout
can on a small terminal, that window's text never shows in the command
line's cells. The other window keeps its size and shows everywhere else.
A click or drag on the command line doesn't reach the window under it, so
it can't follow a link or select text you can't see.

---

#### 3.12 Sink Window (`class='sink'`)

A null window that silently discards all content routed to it. Use this to hide
game streams you do not want to see without creating a visible window.

**Attributes:**

| Attribute | Required | Description |
|-----------|----------|-------------|
| `class` | yes | Must be `'sink'` |
| `value` | yes | Comma-separated list of stream names to discard |

Sink windows do **not** need `top`, `left`, `height`, or `width` attributes --
they are invisible.

The client's own warnings for the main window (problems in the settings, a Ruby
with known security bugs) are not sent to a sink: while a layout sends `main` to
one, they are kept, and shown once a layout with a main window is chosen. They
are in the log meanwhile.

**Examples:**

```xml
<!-- Discard atmospheric messages -->
<window class='sink' value='atmospherics'/>

<!-- Discard both combat and assess streams -->
<window class='sink' value='combat,assess'/>
```

---

#### 3.13 Complete Layout Example

Here is a full working layout that demonstrates all window types:

```xml
<layout id='default'>
  <!-- Main game text (left 2/3 of screen) -->
  <window class='text' top='0' left='0'
          height='lines-3' width='(cols/3)*2'
          value='main' buffer-size='1000'/>

  <!-- Combat text (upper right) -->
  <window class='text' top='0' left='((cols/3)*2)+1'
          height='15' width='cols/3'
          value='combat,assess' buffer-size='100'/>

  <!-- Chat with timestamps (mid right) -->
  <window class='text' top='15' left='((cols/3)*2)+1'
          height='8' width='cols/3'
          value='lnet,thoughts,voln' buffer-size='500' timestamp='true'/>

  <!-- Active spells (lower right) -->
  <window class='percWindow' top='23' left='((cols/3)*2)+1'
          height='10' width='cols/3'/>

  <!-- Experience (bottom right) -->
  <window class='exp' top='33' left='((cols/3)*2)+1'
          height='lines-36' width='cols/3'/>

  <!-- Room players indicator -->
  <window class='indicator' top='lines-3' left='0'
          height='1' width='(cols/3)*2'
          label=' ' value='room players' fg='808080,00ffff'/>

  <!-- Command input -->
  <window class='command' top='lines-2' left='1'
          height='1' width='(cols/3)*2'/>

  <!-- Prompt indicator -->
  <window class='indicator' top='lines-2' left='0'
          height='1' width='1' label='>' fg='ffffff'/>

  <!-- Roundtime countdown -->
  <window class='countdown' top='lines-1' left='0'
          height='1' width='10' label=''
          value='roundtime'
          fg='ffffff,ffffff,ffffff,ffffff' bg='nil,0000ff,ffff00,nil'/>

  <!-- Hand indicators -->
  <window class='indicator' top='lines-1' left='12' height='1' width='2'
          label='L:' fg='0000ff'/>
  <window class='indicator' top='lines-1' left='14' height='1' width='20'
          label=' ' value='left' fg='ffffff,ff00ff'/>
  <window class='indicator' top='lines-1' left='36' height='1' width='2'
          label='R:' fg='0000ff'/>
  <window class='indicator' top='lines-1' left='38' height='1' width='20'
          label=' ' value='right' fg='ffffff,ff00ff'/>

  <!-- Status indicators -->
  <window class='indicator' top='lines-1' left='60' height='1' width='4'
          label='STUN' value='stunned' fg='000000,ffff00'/>
  <window class='indicator' top='lines-1' left='65' height='1' width='3'
          label='BLD' value='bleeding' fg='000000,ff0000'/>

  <!-- Progress bars -->
  <window class='progress' top='lines-1' left='70' height='1' width='5'
          label='' value='health'
          fg='ff0000,ff0000,ff0000' bg='000000'/>
  <window class='progress' top='lines-1' left='76' height='1' width='5'
          label='' value='mana'
          fg='0000ff,0000ff,0000ff' bg='000000'/>
  <window class='progress' top='lines-1' left='82' height='1' width='5'
          label='' value='stamina'
          fg='ffffff,ffffff,ffffff' bg='000000'/>
  <window class='progress' top='lines-1' left='88' height='1' width='5'
          label='' value='concentration'
          fg='00ff00,00ff00,00ff00' bg='000000'/>
  <window class='progress' top='lines-1' left='94' height='1' width='5'
          label='' value='spirit'
          fg='00ffff,00ffff,00ffff' bg='000000'/>

  <!-- Discard atmospheric messages -->
  <window class='sink' value='atmospherics'/>
</layout>
```

---

## 4. Key Bindings

Key bindings map keyboard input to actions or macros. They are defined inside
the `<settings>` root element (not inside a layout).

### Basic Key Binding Syntax

```xml
<key id='<key-name>' action='<action-name>'/>
```

or with a macro:

```xml
<key id='<key-name>' macro='<macro-string>'/>
```

### Available Key Names

The following key names can be used in the `id` attribute:

**Control keys:**

| Name | Key |
|------|-----|
| `ctrl+a` through `ctrl+z` | Control + letter (except `ctrl+c`, `ctrl+q`, `ctrl+s`, `ctrl+z`) |
| `tab` or `ctrl+i` | Tab key |
| `shift+tab` | Shift + Tab (back tab) |
| `enter` or `ctrl+j` | Enter key (line feed) |
| `return` or `ctrl+m` | Return key (carriage return) |

**Navigation keys:**

| Name | Key |
|------|-----|
| `up`, `down`, `left`, `right` | Arrow keys |
| `home`, `end` | Home / End |
| `win_end` | Windows-style End key (alternate keycode) |
| `page_up`, `page_down` | Page Up / Page Down |
| `insert`, `delete` | Insert / Delete |
| `backspace` | Backspace |
| `win_backspace` | Windows-style Backspace (alternate keycode) |

**Function keys:**

| Name | Key |
|------|-----|
| `f1` through `f12` | Function keys F1-F12 |

**Numpad keys:**

| Name | Key |
|------|-----|
| `num_1` through `num_9` | Numpad 1-9 |
| `num_enter` | Numpad Enter |

These names use PDCurses keycodes, which ncurses (macOS and Linux) never
sends, so bindings to them don't fire.

**Modifier combinations:**

| Name | Key |
|------|-----|
| `alt` or `escape` | Alt / Escape (keycode 27) |
| `ctrl+left`, `ctrl+right` | Ctrl + arrow |
| `ctrl+up`, `ctrl+down` | Ctrl + arrow |
| `ctrl+delete` | Ctrl + Delete |
| `alt+left`, `alt+right` | Alt + arrow |
| `alt+up`, `alt+down` | Alt + arrow |
| `alt+page_up`, `alt+page_down` | Alt + Page Up/Down |
| `alt+1` through `alt+5` | Alt + number (for tab switching) |
| `ctrl+?` | Ctrl + ? (keycode 127) |
| `resize` | Terminal resize event (runs the `resize` action when not bound; once per burst of resizes, see `.resize`) |

Ctrl and Alt with arrows, Delete or Page Up/Down need a `TERM` whose terminfo
entry describes modified keys (extended capabilities such as `kNXT3`,
Alt+PageDown). `xterm-256color` has them, and so does `tmux-256color` from a
current ncurses (6.x on Linux). `screen-256color`, and `tmux-256color` on
macOS, don't: the key isn't decoded and types characters such as `5;3~` into
the command line, which are sent with your next command. Alt+PageUp/PageDown
were tested this way; the other combinations rely on the same terminfo
entries. `infocmp -x | grep kNXT3` shows whether your current `TERM` has them.

**Single characters:** Any single character other than a digit can be used
directly as a key name (e.g., `id='a'`).

**Numeric keycodes:** Raw keycode integers can be used (e.g., `id='410'`). An
id made only of digits is always a keycode, so `id='7'` means keycode 7
(Ctrl+G), not the 7 key.

### Available Actions

Actions are predefined behaviors that can be bound to keys:

**Command input:**

| Action | Description |
|--------|-------------|
| `send_command` | Send the current command buffer to the game |
| `send_last_command` | Resend the most recent command sent |
| `send_second_last_command` | Resend the second-most-recent command sent |
| `previous_command` | Navigate to the previous (older) command in history |
| `next_command` | Navigate to the next (newer) command in history |

**Cursor movement:**

| Action | Description |
|--------|-------------|
| `cursor_left` | Move cursor left one character |
| `cursor_right` | Move cursor right one character |
| `cursor_word_left` | Move cursor left one word |
| `cursor_word_right` | Move cursor right one word |
| `cursor_home` | Move cursor to the beginning of the line |
| `cursor_end` | Move cursor to the end of the line |

**Editing:**

| Action | Description |
|--------|-------------|
| `cursor_backspace` | Delete the character before the cursor |
| `cursor_delete` | Delete the character at the cursor |
| `cursor_backspace_word` | Delete the word before the cursor (saved to kill ring) |
| `cursor_delete_word` | Delete the word after the cursor (saved to kill ring) |
| `cursor_kill_forward` | Kill text from cursor to end of line (saved to kill ring) |
| `cursor_kill_line` | Kill the entire line (saved to kill ring) |
| `cursor_yank` | Yank (paste) the kill ring contents at the cursor |

**Window management:**

| Action | Description |
|--------|-------------|
| `switch_current_window` | Cycle focus to the next scrollable window |
| `scroll_current_window_up_one` | Scroll the focused window up by one line |
| `scroll_current_window_down_one` | Scroll the focused window down by one line |
| `scroll_current_window_up_page` | Scroll the focused window up by one page |
| `scroll_current_window_down_page` | Scroll the focused window down by one page |
| `scroll_current_window_bottom` | Scroll the focused window to the bottom (newest content) |
| `resize` | Manually recalculate all window positions and sizes |
| `switch_arrow_mode` | Cycle up/down arrows through history, page scroll, and line scroll modes |

**Tab management:**

| Action | Description |
|--------|-------------|
| `next_tab` | Switch to the next tab in all tabbed windows |
| `prev_tab` | Switch to the previous tab in all tabbed windows |
| `switch_tab_1` through `switch_tab_5` | Switch to tab 1-5 by index |

**Autocomplete:**

| Action | Description |
|--------|-------------|
| `autocomplete` | Complete the current input from command history (see [Autocomplete](#14-autocomplete)) |

### Macro Syntax

Macros are strings that get "typed" into the command buffer with special escape
sequences:

| Escape | Meaning |
|--------|---------|
| `\r` | Press Enter (send the current command) |
| `\x` | Clear the command buffer |
| `\\` | Literal backslash |
| `\@` | Literal `@` character |
| `\?` | Set a backfill position (advanced) |
| `@` | Mark cursor position (after the macro finishes, the cursor moves here) |

**Examples:**

```xml
<!-- F1 sends "look" to the game -->
<key id='f1' macro='look\r'/>

<!-- F2 types "cast" but leaves cursor before pressing enter -->
<key id='f2' macro='cast @'/>

<!-- F3 clears the buffer and types a new command -->
<key id='f3' macro='\xattack\r'/>

<!-- Numpad directions (num_* names don't fire under ncurses; see Numpad keys above) -->
<key id='num_8' macro='north\r'/>
<key id='num_2' macro='south\r'/>
<key id='num_4' macro='west\r'/>
<key id='num_6' macro='east\r'/>
<key id='num_7' macro='northwest\r'/>
<key id='num_9' macro='northeast\r'/>
<key id='num_1' macro='southwest\r'/>
<key id='num_3' macro='southeast\r'/>
<key id='num_5' macro='out\r'/>
```

### Nested Key Combos (Multi-Key Sequences)

You can create multi-key sequences by nesting `<key>` elements. The first key
opens a "combo" context, and the next key press is looked up within that
context.

```xml
<!-- Escape then 'a' sends "attack" -->
<key id='escape'>
  <key id='a' macro='attack\r'/>
  <key id='h' macro='hide\r'/>
  <key id='s' macro='stalk\r'/>
</key>
```

With this binding, pressing Escape followed by `a` sends "attack". Pressing
Escape followed by any key not listed cancels the combo.

Some key names like `alt+1` through `alt+5` are internally represented as
multi-key sequences (Escape + digit). These are handled automatically when you
use those key names.

### Complete Key Binding Example

```xml
<!-- Essential bindings -->
<key id='enter' action='send_command'/>
<key id='left' action='cursor_left'/>
<key id='right' action='cursor_right'/>
<key id='ctrl+left' action='cursor_word_left'/>
<key id='ctrl+right' action='cursor_word_right'/>
<key id='home' action='cursor_home'/>
<key id='end' action='cursor_end'/>
<key id='backspace' action='cursor_backspace'/>
<key id='ctrl+h' action='cursor_backspace'/>
<key id='delete' action='cursor_delete'/>
<key id='ctrl+w' action='cursor_backspace_word'/>
<key id='ctrl+k' action='cursor_kill_forward'/>
<key id='ctrl+u' action='cursor_kill_line'/>
<key id='ctrl+y' action='cursor_yank'/>
<key id='up' action='previous_command'/>
<key id='down' action='next_command'/>

<!-- Window management -->
<key id='tab' action='switch_current_window'/>
<key id='page_up' action='scroll_current_window_up_page'/>
<key id='page_down' action='scroll_current_window_down_page'/>
<key id='alt+page_up' action='scroll_current_window_up_one'/>
<key id='alt+page_down' action='scroll_current_window_down_one'/>

<!-- Tab switching -->
<key id='alt+1' action='switch_tab_1'/>
<key id='alt+2' action='switch_tab_2'/>
<key id='alt+3' action='switch_tab_3'/>
<key id='alt+4' action='switch_tab_4'/>
<key id='alt+5' action='switch_tab_5'/>
<key id='ctrl+n' action='next_tab'/>
<key id='ctrl+p' action='prev_tab'/>

<!-- Numpad movement macros (num_* names don't fire under ncurses; see Numpad keys above) -->
<key id='num_8' macro='north\r'/>
<key id='num_2' macro='south\r'/>
<key id='num_6' macro='east\r'/>
<key id='num_4' macro='west\r'/>
<key id='num_9' macro='northeast\r'/>
<key id='num_7' macro='northwest\r'/>
<key id='num_3' macro='southeast\r'/>
<key id='num_1' macro='southwest\r'/>
<key id='num_5' macro='out\r'/>
<key id='num_enter' macro='go gate\r'/>

<!-- Optional: a terminal resize runs the resize action even without this -->
<key id='resize' action='resize'/>
```

---

## 5. Highlights

Highlights apply foreground and/or background colors to text matching a regular
expression. They work across all text windows (main, combat, chat, experience,
active spells, etc.).

### Syntax

```xml
<highlight fg='<hex-color>' bg='<hex-color>' ul='true'>REGEX_PATTERN</highlight>
```

| Attribute | Required | Description |
|-----------|----------|-------------|
| `fg` | no | Foreground color as a 6-digit hex code |
| `bg` | no | Background color as a 6-digit hex code |
| `ul` | no | Set to `'true'` to underline matching text |

The text content of the element is a Ruby regular expression. Standard regex
features are supported: character classes, quantifiers, alternation, anchors,
lookahead, etc.

### Examples

```xml
<!-- Color your own name magenta -->
<highlight fg='ff00ff'>Yourname</highlight>

<!-- Color roundtime messages red -->
<highlight fg='ff0000'>^\[?Roundtime.*</highlight>

<!-- Color "wait" messages red -->
<highlight fg='ff0000'>^\.\.\.wait \d+ seconds.$</highlight>

<!-- Color exits green -->
<highlight fg='00ff00'>^(Obvious (exits|paths)|Room Exits):</highlight>

<!-- Highlight whispers cyan -->
<highlight fg='00ffff'>^\[Private(To)?\]</highlight>

<!-- Color gems yellow -->
<highlight fg='ffff00'>\b(diamond|emerald|sapphire|ruby|opal|pearl)\b</highlight>

<!-- Highlight deaths red with dark red background -->
<highlight fg='ff0000' bg='330000'>which appears dead</highlight>

<!-- Underline important items -->
<highlight fg='ffff00' ul='true'>cambrinth</highlight>

<!-- Highlight skills by mindstate using color intensity -->
<!-- Mindstate 0 = white (not learning) -->
<highlight fg='ffffff'>\w+:\s+\d+\s\d+%\s+\[\s?0/34\]</highlight>
<!-- Mindstate 1-10 = cyan (learning slowly) -->
<highlight fg='00ffff'>\w+:\s+\d+\s\d+%\s+\[\s?[1-9]|10/34\]</highlight>
<!-- Mindstate 11-20 = green (learning well) -->
<highlight fg='00ff00'>\w+:\s+\d+\s\d+%\s+\[1[1-9]|20/34\]</highlight>
<!-- Mindstate 21-30 = yellow (learning fast) -->
<highlight fg='ffff00'>\w+:\s+\d+\s\d+%\s+\[2[1-9]|30/34\]</highlight>
<!-- Mindstate 31-34 = orange (nearly capped) -->
<highlight fg='ff8700'>\w+:\s+\d+\s\d+%\s+\[3[1-4]/34\]</highlight>
```

### How Highlights Are Applied

- Highlights are applied to text **after** XML tags are stripped.
- With `--speech-ts`, highlights are applied after the timestamp is added, so
  a rule can match it (e.g. `\([0-9]?[0-9]:[0-9][0-9]:[0-9][0-9]\)$` for
  `(9:05:07)` or `(21:00:09)`; the hour has no leading zero).
- When multiple highlight rules match overlapping regions, the rule with the
  **smallest matching range** takes priority (most specific wins).
- Highlight rules are checked in the order they appear in the settings file.
- Highlights are reloaded when you run `.reload`.

### Using XML Entities for Colors

Combine with the DOCTYPE entity definitions for readable color names:

```xml
<!DOCTYPE highlight [
  <!ENTITY red    "ff0000">
  <!ENTITY green  "00ff00">
  <!ENTITY yellow "ffff00">
]>

<settings>
  <highlight fg='&red;'>danger pattern</highlight>
  <highlight fg='&green;'>safe pattern</highlight>
  <highlight fg='&yellow;'>warning pattern</highlight>
</settings>
```

---

## 6. Gag Patterns

Gag patterns suppress (hide) lines that match a regular expression. There are
three types:

### General Gag Patterns

Applied to **all** incoming text. Lines matching a general gag are dropped
before they reach any window.

```xml
<gag>REGEX_PATTERN</gag>
```

A gag is tried against the line as the game sends it, XML tags included, and
then against its text, the way the window shows it. Both have been made ASCII
first (see "A character shows as `?`" under Tips and Troubleshooting). A gag
written against the text therefore still matches when the game puts tags inside
it: a link around each object, creature and player (when Lich identifies as the
Saga client), or a creature's status tag at the start of a line. A gag written
against the tags, such as one that matches `<preset id="whisper">`, still works
too. The text of a component (a part of the room window or a skill of the
experience window) is left out, so a gag on the room lines in the story window
doesn't take the room window's copy with it. A line with no text of its own
(only tags, such as a prompt or a component) is tried as sent only, so a gag on
blank lines, such as `^\s*$`, hides blank lines and nothing else.

A gag that matches only the text hides only the text. The line's other tags
still do their work: the experience bars GemStone sends in front of a search
line still update, as does the room window from the objects DragonRealms can
send after a creature's line. A gag that matches the line as sent hides the
whole line but its stream tags (see Diagnosing Gags below).

When Lich identifies as the Saga client, DragonRealms sends a whole room as one
line. A gag is then tried on each part of the room (name, description, objects,
players, exits) on its own, and hides only the part it matches, as it hid that
part's own line before. A gag that would only match across two parts doesn't
apply. A multi-line gag still applies to the whole line, so one that starts on
a room's text hides the whole room. Its `end` is tried only on the lines after
that one, so an `end` that matches a later part of the same room (such as
`^Obvious paths:`) doesn't end it: the lines after the room are hidden too,
until one matches `end` or the 100-line cap releases the block.

### Combat Gag Patterns

Applied only to text in the **combat** stream. Use these to filter repetitive
combat messages. Combat lines that come with no combat stream (as in some
sessions where Lich identifies as the Saga client, depending on the Lich build)
go to the story window, and combat gags don't apply to them.

```xml
<combat_gag>REGEX_PATTERN</combat_gag>
```

### Multi-line Gag Patterns

Suppress a whole block of lines, not just one. When a line matches the `start`
pattern, that line and every following line are dropped until the block ends.

```xml
<multiline_gag start="REGEX_PATTERN" end="REGEX_PATTERN"/>
```

- `start` (required) is the regex that begins the block. The matching line is
  suppressed.
- `end` (optional) is the regex that ends the block. The line matching `end`
  is also suppressed, and normal display resumes on the next line.
- If `end` is omitted, the block is **prompt-terminated**: it ends at the next
  game prompt (the prompt itself is unaffected). This suits messages that are
  always followed by a prompt, such as sanowret crystal knowledge.

A safety cap releases any block that runs longer than 100 suppressed lines, so
a mistyped `end` pattern can never swallow the stream indefinitely.

### Examples

```xml
<!-- Hide atmospheric moth messages -->
<gag>You also see .* moth</gag>

<!-- Hide weather messages -->
<gag>^A (light|heavy) (rain|snow) (begins|continues) to fall\.</gag>

<!-- Hide "You feel" atmospheric messages -->
<gag>^A warm breeze blows through the area\.</gag>

<!-- Hide combat miss messages -->
<combat_gag>swings wide and fails to connect</combat_gag>

<!-- Hide fumble messages in combat -->
<combat_gag>fumbles? .* attack</combat_gag>

<!-- Hide specific creature ambient text -->
<combat_gag>^An? \w+ (hisses|growls|snarls) menacingly\.</combat_gag>

<!-- Hide sanowret crystal knowledge (header + body), ending at the prompt -->
<multiline_gag start="^Knowledge from your sanowret crystal about .* rings clear in your mind:"/>

<!-- Hide a block bounded by explicit start and end lines -->
<multiline_gag start="^You begin to read the tattered scroll\." end="^The scroll crumbles to dust\."/>
```

### Diagnosing Gags

General and multi-line gags match the raw server line, XML tags included, or
its text (see General Gag Patterns above). A gagged line's text is hidden, but
its stream tags (`<pushStream>`, `<popStream/>`, `<clearStream>`) are still
processed, so a gag can never leave text routed to the wrong window. A line
matched by its text only keeps all its other tags too, but those that color or
link its text.

Start Profanity with `--log-gags` to write every gagged line to the log file:

```
[gag] general /^(?:<.*>)?(?:The|A|An) (?:storm bull|ice archon).../ "<popStream/>A storm bull charges in!"
```

Each entry shows the gag type, the start of the pattern that matched, and the
full raw line, as made ASCII. A general gag that matched the line's text but not the raw line
shows as `general (text)`. Lines that carried a stream tag are marked
`STREAM-TAG`. A gag on a part of a room DragonRealms sends as one line (see
[General Gag Patterns](#general-gag-patterns)) is logged with the part: the
type names it, as in `general (text) room exists`, and the entry shows that
part, not the whole line.

### Notes

- Gag patterns use Ruby regular expression syntax.
- General gags are checked before any text processing or routing.
- Combat gags are checked only for lines in the combat stream.
- Multi-line gags are checked before general gags, against the raw line and
  its text, as general gags are, but always on the whole line, never on one
  part of a room.
- On `.reload`, custom gag patterns from XML are reloaded (defaults are
  preserved).
- Invalid regex patterns are skipped, with a warning in the main window and
  the log.

---

## 7. Dot-Commands

Dot-commands are local ProfanityFE commands (not sent to the game server). Type
them in the command input line. All dot-commands are case-insensitive.

Any input starting with `.` that does not match a dot-command is forwarded to
the game server with the leading `.` replaced by `;` (the Lich command prefix).
A dot-command matches only when its full name is followed by a space or the end
of the line, so Lich scripts whose names start with a dot-command name still
reach Lich: `.arrows` is sent as `;arrows` and `.tabulate` as `;tabulate`,
while `.arrow` and `.tab 2` are handled locally.

When the main window is tabbed and another tab is shown, a dot-command is
echoed in the shown tab, next to its reply, so you see both where you typed
them. Commands sent to the game, including `.` lines forwarded to Lich, are
echoed in the `main` tab, where the game's reply goes.

### .quit

Exit ProfanityFE immediately.

```
.quit
```

### .key

Display the raw keycode of the next key you press. Useful for discovering
keycodes to use in key bindings.

```
.key
```

After typing `.key` and pressing Enter, press any key to see its keycode
displayed in the main window. A mouse click shows the mouse keycode and does
nothing else: it doesn't follow a link under the pointer.

### .reload

Hot-reload the settings XML file. Refreshes highlights, key bindings, gag
patterns, perc-transforms, the history size, and duplicate suppression without
restarting.

```
.reload
```

### .layout

Switch to a named layout defined in the settings file, then resize. A window
the new layout still has keeps what it shows: a text window for any of its
streams, a tabbed window for any of its tabs (tabs the new layout drops lose
their text, new tabs start empty), and the exp, spell, room, indicator,
progress and countdown windows. The new layout's sizes, buffer size,
timestamps, labels, colors and presets apply to the kept windows. Every other
window starts empty.

After the switch, Tab goes through the text and tabbed windows in the new
layout's order. The current window stays current if the new layout keeps it;
otherwise the new layout's first text or tabbed window that fits on the
terminal becomes current.

```
.layout default
.layout combat
.layout minimal
```

### .resize

Windows re-fit to the terminal automatically whenever its size changes; no
command or binding is needed. `.resize` re-fits them by hand, as a fallback:
for a terminal or multiplexer that doesn't report a size change, or a settings
file that binds the `resize` key to something other than `action='resize'`.

A resize, automatic or by `.resize`, re-wraps the text already in every text
and tabbed window (every tab) to the new width, so widening or narrowing the
terminal loses no text. The bottom line of each window stays at the bottom,
and any text selection is cleared. It also builds the windows of the layout
that didn't fit on the terminal until now (see
[Layout Math Expressions](#layout-math-expressions)); what the game sent
before they were built stays where it went.

Dragging the terminal's edge sends many resize events. ProfanityFE waits until
none has come for 0.1 seconds, then re-fits once, at the final size (a single
resize shows within about 0.2 seconds). A key pressed meanwhile re-fits at once,
before the key is handled. A settings binding for the `resize` key also runs
once per burst (after a lone Escape, the pending key combo takes the first
resize, as it takes any key it doesn't list; see
[Nested Key Combos](#nested-key-combos-multi-key-sequences)).

```
.resize
```

### .fixcolor

Reinitialize custom curses colors from the color manager. Use this after
terminal color corruption or theme changes. Only meaningful when custom colors
are enabled.

```
.fixcolor
```

### .resync

Reset the server time offset, forcing recalculation on the next prompt. Fixes
drifted countdown/roundtime timers.

```
.resync
```

### .tab

Manage tabs in tabbed windows.

```
.tab           # List all tabs (active tab marked with *)
.tab 2         # Switch to tab 2 (1-based index)
.tab combat    # Switch to the tab named "combat"
```

When listing tabs, output looks like: `* Tabs: 1:main* 2:combat 3:thoughts`

### .arrow

Cycle the up/down arrow keys through three modes:

- **History mode** (default): Up/Down navigate command history.
- **Page scroll mode**: Up/Down scroll the focused window by one page.
- **Line scroll mode**: Up/Down scroll the focused window by one line.

Each invocation advances to the next mode (history → page → line → history).
The current mode is displayed in the main window after each switch.

```
.arrow
```

This can also be bound to a key:

```xml
<key id='F2' action='switch_arrow_mode'/>
```

### .links

Toggle in-game link highlighting and clicking on or off at runtime.
When enabled, clickable text (inventory items, exits, help links) is
highlighted and can be clicked to execute the associated command.
Disables native terminal text selection while active. Toggle off to
restore text selection. See [Link Display](#12-link-display) for details.

```
.links
```

### .select

Toggle drag-to-select independently of `.links`. Use this to get
Profanity's text selection (drag, double-click word, triple-click line)
without clickable links. Like `.links`, it captures the mouse, so native
terminal selection is unavailable while it is on. Selection is active
when either `.links` or `.select` is on.

```
.select
```

### .draghl

Toggle the live selection highlight that follows the pointer while
dragging. Defaults to on; the choice is saved to
`~/.profanity/settings.json`. The live highlight needs the terminal to
report pointer motion. On the terminals tested (`TERM` xterm,
xterm-256color, screen-256color and tmux-256color, with ncurses 6.0 on
macOS and 6.6 on Linux), ncurses only turns on mouse mode 1000, which
reports presses and releases but no motion, so there the highlight
appears when you release the button, with this on or off.

```
.draghl
```

### .scrollcfg

Launch the interactive mouse scroll wheel calibration wizard. See
[Mouse Scroll Wheel](#13-mouse-scroll-wheel) for details.

```
.scrollcfg
```

### .highlight

Add a temporary cyan highlight for a text string (session only -- not saved to
the settings XML). The match is case-insensitive and literal (no regex). Quotes
around the string are optional but recommended for clarity.

```
.highlight "some string"
.highlight goblin
```

With no argument, lists all active inline highlights:

```
.highlight
```

### .unhighlight

Remove a previously added inline highlight.

```
.unhighlight "some string"
.unhighlight goblin
```

### .effects

Show or toggle which categories are visible in the
[Effects Window](#39-effects-window-classeffects). With no argument, prints the
categories currently shown. With one or more category names (space or comma
separated, case-insensitive), toggles each on or off. Valid names: `spells`,
`buffs`, `debuffs`, `cooldowns`, `custom`.

```
.effects
.effects debuffs cooldowns
.effects custom
```

### .blanklines

By default Profanity does not show the blank lines the game sends between
blocks of a command's output (for example `EXP`, help, or appraisal output),
which keeps the output compact. `.blanklines` turns those interior blank
lines on if you prefer the more spaced-out layout the game sends; with no
argument it toggles the current state, and `on` or `off` sets it explicitly.
Defaults to off; the choice is saved to `~/.profanity/settings.json`. A blank
line the game sends right before a prompt is never shown as an empty row.

You can also set the starting default in your settings XML with
`<blank-lines>on</blank-lines>` (or `off`). Once you use `.blanklines`, the
choice saved in `settings.json` overrides the XML value.

```
.blanklines
.blanklines on
.blanklines off
```

### .help

Display a list of all available dot-commands with brief descriptions.

```
.help
```

---

## 8. Color System

ProfanityFE uses 6-digit hexadecimal color codes throughout (e.g., `ff0000`
for red, `00ff00` for green). These appear in highlight rules, presets,
indicator/progress/countdown `fg` and `bg` attributes, and inline game text
color tags.

### Custom Colors Mode

When custom colors are enabled (the default if your terminal supports it),
ProfanityFE reprograms curses color slots via `Curses.init_color` to display
the exact hex colors you specify. This gives you the full 24-bit color gamut
on terminals that support `can_change_color`.

### Fixed Palette Mode

When custom colors are disabled (or forced off with `--custom-colors=off`),
ProfanityFE finds the nearest match in the standard 256-color palette for each
hex color. This is useful on terminals that do not support color reprogramming.

### Default Colors

| Flag | Default | Description |
|------|---------|-------------|
| `--default-color-id` | `7` | The curses color ID used for the default foreground |
| `--default-background-color-id` | `0` | The curses color ID used for the default background |

These correspond to curses color slot IDs, from 0 up to one less than the
number of colors your terminal has (0-255 on a 256-color terminal, 0-7 on an
8-color one). The default values of 7 (white) and 0 (black) work on most
terminals. `-1` means the terminal's own color and needs `--use-default-colors`
(see below). ProfanityFE refuses to start, with a message saying why, when
either ID is not one it can use: past the terminal's last color, below -1, or
-1 without `--use-default-colors` or on a terminal that can't use its own
colors. It also refuses a terminal with no colors at all.

### Transparent Background

To get a transparent background (matching your terminal's background), use:

```bash
ruby profanity.rb --port=8000 --use-default-colors --default-color-id=-1 --default-background-color-id=-1
```

### Presets

Presets are named color pairs that the game engine references. Define them in
your settings file:

```xml
<preset id='roomName' fg='00ff00'/>
<preset id='roomDesc' fg='cccccc'/>
<preset id='monsterbold' fg='ffff00'/>
<preset id='speech' fg='00ff00'/>
<preset id='whisper' fg='00ffff'/>
<preset id='thoughts' fg='00ffff'/>
<preset id='voln' fg='3ea4a3'/>
<preset id='percWindow' fg='00ffff'/>
```

Common preset IDs used by the game:

| Preset ID | Used for |
|-----------|----------|
| `roomName` | Room title text (also used by room window) |
| `roomDesc` | Room description text (also used by room window) |
| `monsterbold` | Creature names in room objects (also used by room window) |
| `creatureDead`, `creatureSleeping`, `creatureProne` | A dead, sleeping or prone creature in the room window's objects, in place of `monsterbold`. The built-in templates define only `creatureDead`; a state with no preset stays `monsterbold`. Both games report creatures' states: GemStone inside the room objects, just before each creature, and DragonRealms after the room objects. Profanity tells which creature a state belongs to by the creature's link, which GemStone always sends and DragonRealms sends when Lich identifies as the Saga client |
| `speech` | Spoken text |
| `whisper` | Whispered text |
| `thoughts` | Thought network text |
| `voln` | Voln network text |
| `percWindow` | Active spells display color |

### Fixing Color Issues

If colors look wrong after switching terminal themes or after a display glitch,
type `.fixcolor` to reinitialize all custom colors.

---

## 9. Window Scrolling

Text windows and tabbed text windows maintain a scrollable buffer of past
content. The active (focused) window is shown with a bold scrollbar and a
right-pointing triangle indicator at the top.

### Scrolling Keys

These actions must be bound to keys in your settings file (see
[Key Bindings](#4-key-bindings)):

| Action | Effect |
|--------|--------|
| `scroll_current_window_up_page` | Scroll up one page |
| `scroll_current_window_down_page` | Scroll down one page |
| `scroll_current_window_up_one` | Scroll up one line |
| `scroll_current_window_down_one` | Scroll down one line |
| `scroll_current_window_bottom` | Jump to the bottom (newest content) |

### Switching the Active Window

The `switch_current_window` action cycles focus between all scrollable windows
(text windows and tabbed text windows). Typically bound to Tab:

```xml
<key id='tab' action='switch_current_window'/>
```

The active window is indicated by:
- A bold vertical line scrollbar character
- A right-pointing triangle at the top of the scrollbar

An inactive window, text or tabbed, shows no scrollbar, even while it is
scrolled back (a drag held at its edge scrolls it); it gets one when it
becomes the active window.

### Scrollbar Behavior

- When you scroll up, a scrollbar thumb (reversed cell) moves to indicate your
  position in the buffer.
- New text arriving while you are scrolled up does **not** auto-scroll the
  window -- it increments the buffer position instead, so you can read history
  without interruption.
- Scrolling to the bottom resumes auto-scroll behavior (new text appears
  immediately).

### Buffer Size

Each text window has a configurable buffer size (via the `buffer-size`
attribute, default 1000). It counts game lines, however many rows each one
wraps to on screen. When the buffer exceeds this limit, the oldest game line is
discarded whole, never just part of it.

---

## 10. Tab Management

Tabbed text windows combine multiple text buffers into a single display area
with a tab bar at the top.

### Switching Tabs

There are several ways to switch tabs:

**By key binding (action):**

```xml
<key id='alt+1' action='switch_tab_1'/>
<key id='alt+2' action='switch_tab_2'/>
<key id='alt+3' action='switch_tab_3'/>
<key id='ctrl+n' action='next_tab'/>
<key id='ctrl+p' action='prev_tab'/>
<key id='shift+tab' action='switch_tab_reverse'/>
```

`ctrl+tab` can't be bound: terminals send it as a plain Tab.

**By dot-command:**

```
.tab 1          # Switch to first tab
.tab 2          # Switch to second tab
.tab combat     # Switch to the tab named "combat"
.tab            # List all tabs with active tab marked
```

### Tab Activity Indicator

When a background tab receives new content, an asterisk (`*`) appears next to
its name in the tab bar:

```
 1:main | 2:combat* | 3:thoughts*
```

Switching to that tab clears the activity indicator.

### Tab Bar Display

The tab bar occupies the top row of the tabbed window. Each tab is shown as
` N:name ` where N is the 1-based index. The active tab is displayed with
reverse video (inverted colors). Tabs are separated by `|`. A tab bar wider
than the window is cut off at its right edge; tabs past the edge can still be
reached with their index (`alt+N`, `.tab N`) or by cycling.

### Per-Tab Scroll Position

Each tab maintains its own independent scroll position. Scrolling in one tab
does not affect the others, and a tab you scrolled back in keeps showing the
same lines while new text arrives for it in the background.

---

## 11. Stream Routing

The game server sends text tagged with stream identifiers. ProfanityFE routes
each stream to the window(s) configured to receive it via the `value` attribute
on text and tabbed windows.

### Available Streams

| Stream Name | Content |
|-------------|---------|
| `main` | Primary game output (descriptions, actions, etc.) |
| `combat` | Combat messages (attacks, dodges, hits, etc.) |
| `assess` | Assess/appraise results |
| `thoughts` | Thought network (gweth) messages |
| `lnet` | LichNet messages (detected from thought stream) |
| `voln` | Voln network messages |
| `death` | Player death announcements (reformatted with timestamps) |
| `logons` | Player logon/logoff announcements (reformatted with timestamps) |
| `familiar` | Familiar/notification messages (auction, skill gains, etc.) |
| `ooc` | Out-of-character messages |
| `atmospherics` | Atmospheric descriptions (weather, ambient sounds) |
| `exp` | Experience/skill data (wired to exp windows) |
| `percWindow` | Active spells/effects (wired to perc windows) |
| `moonWindow` | Moon data |
| `Spells` | GemStone's list of the spells you know, sent at login (as `<stream id="Spells">` lines after a clear). Not shown without a window of its own |
| `shopWindow` | Shop listings: SHOP WINDOW, and every SHOP after it (DragonRealms sends this stream as `ShopWindow`; either spelling works in a layout, and a tab named either way is named `shopWindow`) |
| `loot` | GemStone loot results (what LOOT or a box search found, and where it went) |
| `room` | Room component data (title, desc, objects, players, exits) |

### Routing Rules

1. If a stream has a dedicated window (listed in that window's `value`), text
   goes to that window.
2. For tabbed windows, the stream name is matched to a tab name. If no matching
   tab exists, text goes to the active tab.
3. Streams without a dedicated window that are in the "known" set (death,
   logons, thoughts, voln, familiar, assess, ooc, shopWindow, combat,
   moonWindow, atmospherics, loot) fall back to the `main` window with their
   preset color applied. The `inv` stream (both games) and GemStone's
   `bounty` and `reserve` updates aren't shown without a window of their own.
4. Room-related streams (`room`, `room title`, `room desc`, `room objs`,
   `room players`, `room exits`) are routed to the room window if one exists.
   By default, inline room text (title, description, objects, players, exits)
   is also shown in the story window. Use `--room-window-only` to suppress it.
5. Stream names are matched exactly, case included. The one exception is
   the shop stream: `ShopWindow` (what DragonRealms sends now) and
   `shopWindow` (what it used to send) are the same stream, in a window's
   `value` or `tabs`, a `<preset>` id and the `<duplicate-suppression>`
   `except` list. For a shop tab, add it to a tabbed window's tabs:
   `tabs='main,combat,assess,shopWindow'`.

**Stream clears.** When the server clears a stream (`<clearStream>`) and sends
its whole content again, as moonwatch.lic does for `moonWindow` every minute,
or GemStone does for `Spells`, `bounty` and `inv`, the window that shows that
stream alone is emptied first, so it shows only the newest copy. In a tabbed
window only that stream's tab is emptied. A window whose `value` lists more
than one stream keeps its scrollback. `main`, the room window and a stream
that falls back to `main` are never cleared. The spell window (`percWindow`)
has its own refresh, described above.

### Special Stream Processing

- **death**: Death messages are reformatted to `HH:MM PlayerName` with a red
  timestamp.
- **logons**: Logon/logoff messages are reformatted to `HH:MM PlayerName` with
  colored timestamps (green for login, yellow for logout, orange for
  disconnect).
- **thoughts**: Messages matching the LNet pattern are rerouted to the `lnet`
  stream.
- **percWindow**: Spell names are automatically abbreviated using a built-in
  lookup table. Perc-transforms from the settings file are also applied.
- **combat**: Combat gag patterns are checked before routing.

### Notification Stream

Short notes extracted from game text (script `***STATUS***` lines, almanac
discoveries, empath assessments, scroll spells, tarantula and focus messages,
auctions, and similar) go to the `familiar` stream by default. To send them to
a different window, name its stream:

```xml
<notification-stream>ooc</notification-stream>
```

The stream must have a window in your layout (for example a text window with
`value='ooc'`), otherwise the notes are dropped. Script names in STATUS lines
may contain letters, digits, `_`, `-`, and `/`, and status text starting with a
digit is ignored. The setting is refreshed on settings reload; removing the
element and reloading restores the default (`familiar`).

### Duplicate Suppression

Some game text arrives on a stream (for example `speech` in GemStone or
`whispers` in DragonRealms) and then, right after, as an identical line in the
main window. When the stream has a window of its own, Profanity hides that
repeated main-window copy by default. To keep the main copy for some streams,
list their IDs in `except` (comma-separated; any stream ID works, including
ones scripts send). Stream IDs are case-sensitive, as in layouts, and an
unknown ID is accepted without a warning:

```xml
<duplicate-suppression except='speech,whispers'/>
```

To show every main-window copy, turn suppression off:

```xml
<duplicate-suppression enabled='off'/>
```

`enabled` accepts `on`/`off`, `true`/`false`, `yes`/`no` or `1`/`0`; any other
value is logged and the default (on) is used, even if the file loaded before
had it off. If the file has more than one
`<duplicate-suppression>` element, the last one wins. The setting is refreshed
on settings reload; removing the element and reloading restores the default
(on, with no exceptions).

### Perc-Transforms

You can define text transformations for the percWindow stream to further
shorten or modify spell display text:

```xml
<!-- Remove duration unit text to save space -->
<perc-transform pattern=" (roisaen|roisan)" replace=""/>

<!-- Shorten "minutes" to "min" -->
<perc-transform pattern="minutes" replace="min"/>
```

The `pattern` attribute is a Ruby regular expression. The `replace` attribute
is the replacement string (defaults to empty string if omitted).

---

## 12. Link Display

The `--links` flag enables colored highlighting and clicking of in-game link
tags. Both GemStone (`<a>` tags) and DragonRealms (`<d cmd='...'>` tags) are
supported. When enabled, link text is rendered using the `links` preset color
(falls back to blue `5555ff` if no preset is defined). All built-in templates
include a `links` preset by default.

The link color only shows on text that has no other color. A creature's name
(`monsterbold`), a highlight or a preset under a link keeps its own color, and
the text stays clickable. This matters in GemStone, and in DragonRealms when
Lich identifies as the Saga client, which puts a link around every object,
creature and player. The room players indicator follows the same rule: a
player's name a highlight or a preset covers shows that color there too, and a
linked name nothing else colors is drawn in the link color.

**Clickable links:** When `.links` is enabled, clicking on highlighted link
text sends the associated command to the game server. In DragonRealms, this
executes the `cmd` attribute (e.g., `get #40872332`). The command is echoed
to the main window as if you had typed it. A double or triple click on a link
sends its command once, with `.draghl` on or off.

**GemStone coord links:** some GemStone links carry a `coord` attribute
(the exits in "Obvious paths:", ACCEPT/DECLINE on an offer, a merchant's pay
link, TARGET RANDOM and TARGET CLEAR). Their command is the one the game's
command table (`<cmdlist>`) gives that coord, with the link's noun and object
id put in. Profanity uses the table if the server sends one, but doesn't ask
for it and has no table of its own, and the servers seen so far haven't sent
one. Until one arrives, such a link isn't highlighted and a click on it sends
nothing; type the command instead. The room window's exits stay clickable
when they come from the game's room exits component (`<d>` links), as on
most moves; when only the "Obvious paths:" line brings them (for example
after a LOOK with no move), they are coord links too.

**Text selection:** When `.links` (or `.select`) is on, you can drag to
select text within any window. The selection is clamped to the window
boundary — dragging in the main window won't bleed into adjacent windows.
Selections are anchored to the text itself, not the screen position: if new
lines arrive between press and release, you still copy the text you pressed
on, even after it scrolls. On the terminals tested (see `.draghl`) the
highlight appears when you release the button; following the pointer live,
and auto-scrolling while the pointer is held at a window's top or bottom
edge, need pointer-motion reports, which those don't send. Double-click
selects the word under the cursor, and triple-click selects the whole line.
Lines that were word-wrapped for display are copied as one logical line,
without the mid-sentence breaks. A brief
`[copied N chars]` note appears in the main window after each copy.
Selected text is copied to the system clipboard with `pbcopy` (macOS),
`wl-copy` (Wayland) or `xclip` (X11), sent via OSC 52 (if your terminal
supports it), and saved to `~/.profanity/selection.txt` (readable only by
you, even if the file already existed). If the clipboard tool is missing or
fails, that is noted in the log and the other two still work.
Native terminal selection is unavailable while `.links` or `.select` is on
because the terminal hands the mouse to Profanity — but nearly all terminal
emulators bypass mouse capture when you hold a modifier: **Shift+drag**
(Option+drag on macOS) still gives you native selection at any time.
Toggle `.links` and `.select` off if you prefer native selection without
the modifier.

To customize the link color, override the `links` preset in your settings XML:

```xml
<preset id='links' fg='5f87ff'/>
```

You can toggle link highlighting at runtime with the `.links` dot-command
without restarting.

---

## 13. Mouse Scroll Wheel

ProfanityFE supports mouse scroll wheel input for scrolling the active text
window. Because terminal emulators send different escape sequences for scroll
events, calibration is required.

### Calibration

Run the `.scrollcfg` command to start the interactive calibration wizard. It
will prompt you to scroll up and then scroll down so it can learn the keycodes
your terminal sends. Follow the on-screen instructions. Mouse clicks (left,
middle and right) are ignored while it listens, so a click can't be learned as
the wheel.

Run `.scrollcfg` again before it finishes to cancel. Cancelling keeps the wheel
settings you had before; nothing learned so far is used or saved.

### Saved Settings

Scroll wheel settings are saved automatically to `~/.profanity/settings.json`.
They persist across sessions -- you only need to calibrate once per terminal
emulator.

---

## 14. Autocomplete

ProfanityFE provides command-line autocomplete via the `autocomplete` action.
Bind it to a key (typically Tab) in your settings file:

```xml
<key id='tab' action='autocomplete'/>
```

When you press the bound key, ProfanityFE searches the commands you sent for
ones that start with the whole command line (wherever the cursor is):

- **Single match:** the command line is auto-filled with the matched command.
- **Multiple matches:** a numbered list of candidates is displayed in the main
  window, and the common prefix is filled in automatically. The list shows at
  most 20 candidates, most recent first; if there are more, a last line such
  as `[... 5 more]` says how many were left out (the `[autocomplete:25]`
  header still gives the full count). The common prefix comes from all
  matches, listed or not.

Whenever text is filled in, the cursor moves to the end of the command line.

---

## 15. Process Title

ProfanityFE updates three things to show your character name and game state:

1. **Process name** (`ps` output) -- via `Process.setproctitle`
2. **Terminal title** (title bar of xterm/iTerm/etc.) -- via `\033]0;` escape
3. **Screen/tmux window name** (window list) -- via `\ek` escape

The process name and terminal title show:

```
CharName [prompt:room]
```

The room is the room window's title row without the brackets around the
room's name: the name, then whatever the game sends after it. For
DragonRealms that includes the room number (e.g.,
`Charname [H:Bosque Deriel, Shacks (230008)]`). GemStone's room number
(ShowRoomID), which its room subtitle sends after a dash
(`Subterrain, Pit - 4216057`), is shown the same way, in the room window's
title row (`[Subterrain, Pit] (4216057)`) and in the terminal title
(`Charname [Subterrain, Pit (4216057)]`). The screen/tmux window
name shows only the character name to keep the window list compact.

Title escape sequences are written to standard output after each game
line's screen update has finished, so they don't interleave with curses
output. Updates are dedup'd -- the escape only fires when the title
actually changes.

This is especially useful when running multiple characters in tmux or GNU
Screen -- each pane/window shows which character is active. The title
updates dynamically on every prompt and room change.

The screen/tmux window name is only set when ProfanityFE itself runs
inside screen or tmux (`$STY` or `$TMUX` is set). `$TERM` alone isn't
trusted: a `TERM=screen-256color` exported with no multiplexer running
would make terminals such as MobaXterm print the name as text. If you run
screen/tmux locally and SSH to another host to start ProfanityFE, those
variables don't cross the SSH connection, so the window name isn't set
there; the terminal title still is.

Disable this behavior with the `--no-status` flag if your terminal does not
support title updates or you find it distracting.

---

## 16. Tips and Troubleshooting

### Terminal Requirements

- Your terminal must support at least 256 colors for the best experience.
  Check with `tput colors` -- it should return 256 or higher.
- For custom colors (exact hex colors), your terminal must support
  `can_change_color`. Most modern terminals do (iTerm2, kitty,
  gnome-terminal, Windows Terminal).
- A minimum terminal size of approximately 120 columns by 40 rows is
  recommended for the default layout.

### Common Issues

**Colors look wrong or garbled:**
- Run `.fixcolor` to reinitialize colors.
- Try `--custom-colors=off` to fall back to the 256-color palette.
- Make sure your `TERM` environment variable is set correctly (e.g.,
  `xterm-256color` or `screen-256color`).

**Windows are misaligned or overlapping:**
- Windows re-fit automatically on every terminal resize; `.resize` re-fits
  them by hand if the terminal didn't report the change.
- Check that your layout expressions do not produce negative values or
  positions beyond the terminal dimensions.

**A window of the layout is missing:**
- A window whose place is off the terminal isn't built until the terminal
  is large enough. Enlarge the terminal (or run `.resize` after enlarging
  it) and the window appears where the layout puts it.

**Terminal resize not detected:**
- Windows re-fit on the terminal's resize event without any binding. If your
  settings file binds the `resize` key to something other than
  `action='resize'`, that binding runs instead.
- If the terminal or multiplexer doesn't report the change, type `.resize`
  after resizing.

**Countdown timers are wrong:**
- Type `.resync` to reset the server time offset.

**Key does not work or produces unexpected behavior:**
- Use `.key` to discover the actual keycode your terminal sends for that key.
- Check the log for `Unknown key id '<id>', binding ignored`: a binding whose
  id names no key is skipped, and the rest of the settings still load.
- Some key combinations may not be available in all terminals (especially
  inside tmux or GNU Screen). For example, Ctrl+Tab arrives as a plain Tab,
  and under `TERM=screen-256color` Ctrl+PageUp/PageDown and
  Alt+PageUp/PageDown aren't decoded (they type characters into the command
  line instead). Modified keys need terminfo support: see "Modifier
  combinations" under Available Key Names.

**Settings file doesn't load:**
- At startup, the error names the file and the reason (for example "Settings
  file is empty" or the XML parser's message with a line number).
- `.reload` parses the file first and only applies it if it loads: on an
  error it shows the reason and keeps the settings you had.
- A file that loads can still hold a pattern that isn't valid (a gag,
  highlight or perc-transform), a layout expression that can't be worked
  out, or an unknown layout name. Each one is skipped and named on a line
  starting with `*` in the main window, and in the log. A problem is shown
  once: `.reload` shows the problems still in the file again, and `.layout`
  the problems in the layout. While the layout has no main window, sends
  `main` to a sink, or gives `main` only a one-row tabbed window (its tab
  bar), the problems are kept until a main window shows them.

**A character shows as `?`:**
- Text from the game connection is shown as ASCII. Game text is ASCII;
  other characters come from Lich scripts (their own banners, quotes and
  arrows, or other players' text they pass on). Two of Ruby's security
  bugs in regular expressions and strings, fixed on 2026-11-18, can be
  reached through such characters or a NUL byte in that text, so the
  client takes them out where the text comes in. Upgrading Ruby to 4.0.10
  or later is still the fix; the client warns at startup on an affected
  release.
- The characters scripts use most are drawn with ASCII look-alikes: curly
  quotes and primes as `'` and `"`, dashes as `-`, an ellipsis as `...`,
  a no-break space as a space, the arrows `→` and `←` as `->` and `<-`,
  and box-drawing lines as `-`, `|`, `=` and `+`. Any other character
  outside ASCII (an accented letter, another symbol, an emoji) shows as
  `?`. So does each malformed UTF-8 sequence: one question mark per
  malformed sequence, so two stray bytes in a row show as `??` and a
  character cut short shows as one `?`. NUL bytes are dropped.
- A `←` inside a tag, or in the text of a hand, spell or prompt, shows as
  `?`. So does each such character on a line where a look-alike quote or
  `>` would change what the client reads as markup (next to a tag a
  script got wrong).
- An id (of a custom timer, a stream or a window) keeps one key: each
  character outside ASCII, and each `%`, is written as `%` codes, as in
  `caf%C3%A9`, both where it comes in and where a layout names it, so a
  layout window, tab, sink or preset named `café` still gets that
  stream. A custom timer with no label shows its id with look-alikes.
- A highlight or gag written with a character outside ASCII no longer
  matches. Use `.highlight caf?` for a highlight typed in the client
  (it matches the text literally), or `caf\?` in an XML highlight or
  gag pattern.

### Logging

ProfanityFE writes errors and debug information to a log file. The default
location depends on how you launch:

- **With `--char=<name>`:** log file defaults to `~/.profanity/<charname>.log`
- **Without `--char`:** log file defaults to `profanity.log` in the current
  working directory

The `--log-file=<path>` flag overrides the log path entirely. The
`--log-dir=<dir>` flag sets the directory while keeping the default filename
(`<charname>.log` with `--char`, else `profanity.log`).

The log file is checked before the client starts:

- A `--log-file` or `--log-dir` that can't be written (a directory that
  doesn't exist, or one you can't write to) stops the client with the reason,
  like a mistyped option. So does a log file that isn't a regular file (a
  named pipe, or a terminal such as `/dev/stderr`); `/dev/null` is accepted,
  for no log at all.
- If the default location can't be written (for example, you started the
  client from a read-only directory), the log goes to
  `~/.profanity/profanity.log` instead, and a line on the terminal says so.
  You can read it after the client exits.

If the log file stops taking writes during a session (a full disk, say),
those log messages are lost. They are never drawn over the screen.

Check the log file if something goes wrong.

### GNU Screen and tmux

When running inside Screen or tmux:
- Use `--custom-colors=off` if colors look wrong.
- Windows re-fit automatically when the outer terminal resizes; if they
  don't, run `.resize` (or bind it to a key).
- Some key combinations (especially Alt+key) may be intercepted by the
  multiplexer. Adjust your Screen/tmux configuration or use alternative
  bindings.

### Lich Integration

ProfanityFE connects to the port that Lich opens for frontend connections.
When starting Lich, note the port number it reports and pass it to ProfanityFE
with `--port=<port>`.

On connect, ProfanityFE automatically sends a `look` command as soon as the
first game prompt is received. This ensures the room window is populated
immediately without requiring manual input.

Commands starting with `.` that are not recognized as dot-commands are
forwarded to the game server with the leading `.` replaced by `;`, which is the
standard Lich script command prefix. For example, typing `.e echo hello` sends
`;e echo hello` to Lich.

#### The rich stream and `--rich-stream`

Lich identifies to DragonRealms as the Saga client, so DragonRealms sends it
its rich stream: the room as one `<room>` block, an `<a exist>` link around
every object, creature and player, and doubled bold around the creatures in
a room's objects. A Lich that rewrites that stream for front ends that can't
read it sends Profanity the old stream's shape instead (the room as separate
lines with a compass, no links, single bold), unless Profanity tells it which
parts it reads. GemStone's stream is unaffected: Lich leaves its links and
bold alone, and it sends no `<room>` block.

With `--rich-stream`, Profanity sends this line right after its PID, each
time it connects:

```
SET_FRONTEND_CAPS room_element game_links double_bold
```

A Lich that reads the line (lich-5 #1726 and later) then sends this
connection the rich stream as the game sent it, and sends no reply. It
applies to Profanity's connection only: another front end attached to the
same Lich keeps what it gets.

`--rich-stream` is off by default because a Lich that doesn't know the line
passes it to the game as if you had typed it, once each time Profanity
connects, and Profanity can't tell which kind of Lich it is talking to (Lich
doesn't answer the line). Without the flag, Profanity sends only its PID, as
it always has, and shows whichever stream Lich sends; it reads both.

Instead of `--rich-stream`, you can start Lich with
`--frontend-caps=room_element,game_links,double_bold`, which gives the same
set to every front end attached to that Lich that doesn't declare its own.

### Performance

- **Settings cache:** Parsed XML settings are cached as a Marshal file in
  `~/.profanity/` (e.g. `mahtra.settings.cache`). The first load parses the
  XML normally; subsequent launches load the cache in ~1ms instead of ~230ms.
  The cache auto-invalidates when the XML file is modified, and `.reload`
  works normally (editing the XML makes it newer than the cache).
- **Boot profiling:** Use `--profile` to log a timing breakdown of each
  startup phase to the log file. Useful for diagnosing slow launches.
- The `buffer-size` attribute controls how many game lines each text window
  retains. Very large values (10000+) may increase memory usage, and make a
  terminal resize slower, since every stored line is re-wrapped (a tabbed
  window's hidden tab is re-wrapped the first time it is shown after the
  resize, so that switch can pause too).
- ProfanityFE batches screen updates and delays rendering when more server data
  is available, reducing flicker during heavy output.
- Curses rendering is synchronized via `CursesRenderer` (a reentrant `Monitor`)
  to prevent display corruption between the input thread, server read thread,
  and timer threads. The server thread holds the monitor for the entire line
  processing cycle so that indicator, text, and countdown `noutrefresh` calls
  are flushed atomically with `doupdate`.

### Command History

- Commands shorter than 4 characters are not saved to history (except
  all-digit commands, which are always saved).
- A command identical to the one before it is not saved again. The same
  command sent earlier, with other commands in between, is saved.
- Use Up/Down arrows to navigate history.
- Pressing Down when at the newest entry clears the command line and saves the
  current text to history.
- Up/Down also show what you left behind while browsing: a line saved with
  Down, and your edits to a recalled command. `send_last_command`,
  `send_second_last_command` and autocomplete use only the commands you sent,
  never those.
- History keeps the newest 1000 commands; older ones are dropped. To keep a
  different number, set it in the settings file (0 keeps none):

  ```xml
  <history-size>5000</history-size>
  ```

  The value must be a whole number; any other value is logged and the default
  is used. It is refreshed on settings reload; a smaller size drops the oldest
  commands with the next command you send.

### Kill Ring (Cut/Paste)

ProfanityFE has a readline-style kill ring:
- `cursor_backspace_word` and `cursor_delete_word` save deleted text.
- `cursor_kill_forward` saves text from cursor to end of line.
- `cursor_kill_line` saves the entire line.
- `cursor_yank` pastes the most recently killed text.
- Successive kill operations accumulate text in the kill buffer (like Emacs).

---

## 17. Sample Login Script

Here's a sample login script for Linux that launches Lich and connects
ProfanityFE automatically. Usage: `./gemstone.sh <CHARNAME>`

> **Note:** You may need to adjust `TERM` based on your terminal emulator
> (e.g., `xterm-256color` vs `screen-256color`).

```bash
#!/bin/bash
set -e

port=8000
CHAR=$1
LICH_BIN=~/lich-5/lich.rbw
PROFANITY_BIN=~/ProfanityFE/profanity.rb

lookup_char_port () {
  local char=$1
  port=$(ps a | egrep -0 "\-\-login $char \-\-detachable-client=([0-9]+)" | egrep -o "[0-9]+" | sort | tail -n1)
}

if [[ -z $CHAR ]]; then
  echo "Usage: gemstone.sh {{character_name}}"
  exit
fi

if [[ -z $DISPLAY ]]; then
  echo "Detected empty DISPLAY setting, defaulting to :0"
fi

echo "Attempting to login as $CHAR..."

if ps aux | \grep [l]ich | \grep -i $CHAR; then
  lookup_char_port $CHAR
  echo "Detecting existing connection on port $port"
else
  if ps a | \grep [d]etachable-client; then
    max_port=$(ps a | grep -Eo "\-\-detachable-client=([0-9]+)" | egrep -o "[0-9]+" | sort | tail -n1)
    port=$(expr $max_port + 1)
  fi
  echo "Detecting existing clients but no connection for this character. Using Port[$port]"
  echo "ruby $LICH_BIN --login $CHAR --detachable-client=$port --without-frontend 2> /dev/null &"

  ruby $LICH_BIN --login $CHAR --detachable-client=$port --without-frontend 2> /dev/null &
  sleep 4
fi

for i in {1..10}; do
  echo "Attempting to connect to lich process... "
  echo "ruby $PROFANITY_BIN --port=$port --char=$CHAR"
  if ruby $PROFANITY_BIN --port=$port --char=$CHAR; then
    echo "Done"
    break
  else
    echo "Failed to establish connection, trying again in 3 seconds..."
    sleep 3
  fi
done
```
