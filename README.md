# logid-c

A lightweight (~145 KB), zero-dependency **C11** macOS background daemon, `btop`-style config TUI, and optional native **SwiftUI Settings GUI** (`gui/`) that unifies:
- **Logitech MX Master & MX Keys** hardware control over HID++ 2.0 (replaces `OpenLogi.app`)
- **macOS Window Tiling & Drag-to-Edge Snap Areas** with translucent preview overlay (replaces `Rectangle Pro.app`)
- **Automatic BSP & Stack Window Tiling** with keyboard navigation (replaces SIP-enabled `yabai` + `skhd`)
- **MacBook / Magic Trackpad Multitouch Gestures** via `MultitouchSupport.framework` (replaces `Multitouch.app`)

Built directly on macOS system frameworks (`IOKit`, `CoreFoundation`, `CoreGraphics`, `ApplicationServices`, lazy-loaded `AppKit`).

## Features

### 1. Logitech MX Master & MX Keys (HID++ 2.0)
- **Transports**: Bluetooth Low Energy (`0xFF43`), USB, Logi Bolt (`0xC548`), Unifying (`0xC52B`)
- **MX Master**: DPI (`0x2201`), SmartShift / SmartShift Enhanced (`0x2110` / `0x2111`), mouse-only hardware scroll reversal (`0x2121`, trackpad untouched), Thumb Wheel → macOS Volume Up/Down (`0x2150` + `CGEventTap`), ReprogControlsV4 (`0x1B04`) button diversion & RawXY thumb-button swipe gestures, `space_next_loop` desktop cycling
- **MX Keys**: Fn-Lock (`0x40A3` / `0x40A2` / `0x40A0`), Backlight (`0x1982` / `0x1983`), OS Layout (`0x4531`), Disable Keys (`0x4521`)
- **Lifecycle**: Hotplug & sleep/wake auto-reapply, clean button un-divert on exit

### 2. Window-Tiling Manager & Snap Areas
- **95+ Tiling Actions** via `AXUIElement` (with `AXEnhancedUserInterface` workaround for Chrome/Electron/VS Code, 2-pass `Size → Position → Size`, and `BestEffort` screen-bounds clamping):
  - **Maximize**: `maximize` (`⌃⌥↩`), `almost_maximize`, `maximize_height` (`⌃⌥⇧↑`)
  - **Halves**: `left` (`⌃⌥←`), `right` (`⌃⌥→`), `center`, `top` (`⌃⌥↑`), `bottom` (`⌃⌥↓`)
  - **Corners**: `top_left` (`⌃⌥U`), `top_right` (`⌃⌥I`), `bottom_left` (`⌃⌥J`), `bottom_right` (`⌃⌥K`)
  - **Thirds, Fourths, Fifths, Sixths, Eighths, Ninths, Fill**: `first_third` (`⌃⌥D`) + full grid layouts
  - **Display & Space**: `next_display`, `prev_display`, `next_display_centered` (`⌃⌥⌘→`), `prev_display_centered` (`⌃⌥⌘←`), `next_space`, `prev_space`
  - **Snap, Size, Other, Multi-Window**: `larger` (`⌃⌥=`), `smaller` (`⌃⌥-`), `move_to_center` (`⌃⌥C`), `restore` (`⌃⌥⌫`), `last`, `left_and_right`, `corner_tiles`, `thirds_tiles`, `cascade_app`, etc.
- **Drag-to-Edge Snap Areas**: Drag any window to a screen edge or corner to see a translucent Apple-blue preview rectangle and release to snap.
- **Automatic BSP & Stack Tiling (`[bsp]`, off by default)**: Optional `yabai` + `skhd`-style automatic window manager with per-display binary space partitioning (`bsp`), `stack`, and `float` layouts, configurable outer padding, inner `window_gap`, `split_ratio`, `float_apps` exclusions, and built-in hotkeys (`opt+h/j/k/l` focus, `opt+shift+h/j/k/l` swap, `opt+r` rotate, `opt+shift+0` balance, `opt+shift+=/−` resize, `opt+t` toggle float, `opt+m` cycle layout, `opt+n/p` stack next/prev).

### 3. Trackpad Multitouch Gestures
- **48 Gestures** (One, Two, Three, and Four Touch):
  - Corner taps & clicks (`tap_1_*`, `click_1_*`)
  - 2-finger left-edge swipe (`swipe_2_left_edge`) & TipTaps (`rest_1_tap_1_*`, `rest_2_tap_1_*`, `rest_3_tap_1_*`)
  - 3-finger & 4-finger clicks (`click_3` defaults to `middle_click`, `click_4`), taps (`tap_3`, `tap_4`), swipes (`swipe_3_*`, `swipe_4_*`), and rest-keep-1 slides (`rest_3_keep_1*`, `rest_4_keep_1*`)

### 4. Interactive `btop`-Style TUI (`--ui`)
- Multi-pane terminal UI with live battery/DPI meters, **6 tabs** (`1 Mouse`, `2 Gestures`, `3 Buttons`, `4 Keyboard`, `5 Tiling`, `6 Trackpad`), contextual Inspector, and `btop-dark` / `btop-light` themes (`t` to toggle).

### 5. Native SwiftUI Settings GUI (`gui/`)
- Zero-dependency SwiftPM macOS 13+ app with **9 tabs** (`Mouse`, `Gestures`, `Buttons`, `Keyboard`, `Trackpad`, `Tiling`, `BSP`, `Daemon`, `Settings`).
- Live device & battery status, interactive mouse/keyboard/trackpad diagrams, `⌘F` search, undo/redo, unsaved-changes diff popover, System / Light / Dark themes, and config import/export/validation.

## Quick Start

### Build
```bash
make                              # C11 daemon -> build/logid (-Os, dead_strip, strip -x, signed with "Logid-C Dev")
cd gui && swift build -c release  # Optional SwiftUI Settings GUI -> gui/.build/release/LogidSettings
```

### Usage
```bash
./build/logid --list                                # Devices, battery, DPI, SmartShift, wheel state
./build/logid --features                            # + full HID++ 2.0 feature table
./build/logid --ui [-c config.ini.example]          # Launch btop-style config UI
./gui/.build/release/LogidSettings                  # Launch native SwiftUI Settings GUI
./build/logid --tile left                           # One-shot window tiling action
./build/logid --bsp reflow                          # One-shot BSP/Stack tiling action
./build/logid --apply  -c config.ini.example        # One-shot hardware apply
./build/logid --daemon -c config.ini.example        # Foreground daemon (Ctrl+C to stop)
```

### Install as a Background Service (`launchd`)
```bash
# Recommended: install as signed /Applications/Logid.app (no Dock icon) + /usr/local/bin/logid symlink
make install-app
make uninstall-app

# Or bare binary only (/usr/local/bin/logid)
make install
make uninstall
```
Logs are written to `/tmp/logid-c.log` and `/tmp/logid-c.err` with timestamps (`HH:MM:SS INFO [subsys] ...`).

## Configuration (`~/.config/logid-c/config.ini`)
See [config.ini.example](config.ini.example) for a complete template covering `[mx_master]`, `[mx_keys]`, `[gestures]`, `[buttons]`, `[tiling]`, `[trackpad]`, and `[bsp]`.

### Available Actions (Buttons, Mouse Gestures & Trackpad)
`mission_control`, `app_expose`, `space_left`, `space_right`, `space_next_loop`, `browser_back`, `browser_forward`, `copy`, `paste`, `smartshift_toggle`, `volume_up`, `volume_down`, `volume_mute`, `media_play`, `media_next`, `media_prev`, `middle_click`, `none`

## macOS Permissions
Grant **Accessibility** and **Input Monitoring** (System Settings → Privacy & Security) to `/Applications/Logid.app` (after `make install-app`) or `build/logid` when running locally. Because `make` signs every build with the local `Logid-C Dev` certificate (`com.logid-c.agent`), TCC grants persist across rebuilds.
