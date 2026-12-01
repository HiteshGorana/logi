<p align="center">
  <img src="assets/icon.png" alt="Logid App Icon" width="128" height="128" />
</p>

<h1 align="center">Logid (<code>logid-c</code>)</h1>

<p align="center">
  Ultra-lightweight (~180 KB daemon binary, <strong>~3.5–6.3 MB RAM</strong>), zero-dependency <strong>C11</strong> macOS background daemon paired with a native <strong>SwiftUI</strong> app (<code>Logid.app</code>) and <code>btop</code>-style terminal UI.
</p>

<p align="center">
  <strong>Proprietary Software — Not Open Source. All Rights Reserved.</strong>
</p>

---

Built as a **modular suite of essential macOS mini-apps** — enable only what you use. **Every module (including MX Mouse and MX Keyboard) is optional**, and **disabled modules cost zero CPU and zero RAM** (no `CGEventTap` mask bits, no `IOHIDManager` / HID threads, no background timers, no framework loading).

Replaces 6+ heavy Electron/background apps with one tiny native macOS utility:
- **Logitech MX Master & MX Keys** HID++ 2.0 control *(optional — replaces Logi Options+ / OpenLogi)*
- **Radial Menu (Actions Ring)** on-demand 8-slice cursor ring *(optional — 0 MB RAM while idle)*
- **Window Tiling & Drag-to-Edge Snap Areas** with multi-monitor traversal *(optional — replaces Rectangle Pro)*
- **Automatic BSP & Stack Window Tiling** with keyboard navigation *(optional — replaces SIP-enabled yabai + skhd)*
- **MacBook / Magic Trackpad Multitouch Gestures** *(optional — replaces Multitouch / BetterTouchTool)*
- **On-Demand Screenshot Capture & Annotation Editor** *(0 MB RAM until triggered — replaces Shottr / CleanShot basic capture)*

Built directly on macOS system frameworks (`IOKit`, `CoreFoundation`, `CoreGraphics`, `ApplicationServices`, lazy-loaded `AppKit`, `Vision`). Zero third-party dependencies.

---

## Features

### 1. Logitech MX Master & MX Keys (HID++ 2.0 — Optional)
- **Independent Enable/Disable Toggles**: Turn off `[mx_master]` or `[mx_keys]` if you don't own Logitech hardware — when both are disabled, the daemon skips `IOHIDManager` and spawns **0 HID threads**.
- **Transports**: Bluetooth Low Energy (`0xFF43`), USB, Logi Bolt (`0xC548`), Unifying (`0xC52B`)
- **MX Master**: DPI (`0x2201`), SmartShift / SmartShift Enhanced (`0x2110` / `0x2111`), mouse-only hardware scroll reversal (`0x2121`, trackpad untouched), Thumb Wheel → macOS Volume (`0x2150` + `CGEventTap`), ReprogControlsV4 (`0x1B04`) button diversion & RawXY thumb-button gestures, multi-monitor active-display `space_next_loop` desktop cycling
- **MX Keys / MX Keys S**: Fn-Lock (`0x40A3` / `0x40A2` / `0x40A0`), Backlight (`0x1982` / `0x1983`), macOS OS Layout (`0x4531`), Disable Keys (`0x4521`), custom F-key remaps
- **Lifecycle**: Hotplug & sleep/wake auto-reapply, clean hardware button/key un-divert on exit or disable

### 2. On-Demand Radial Menu / Actions Ring (`[radial]`, Optional)
- **0 MB RAM while idle**: Spawned on demand at the cursor position when triggered.
- **Flexible Triggers**: Trigger via global hotkey (e.g. `⌥Space`), any MX Mouse button, or any Trackpad multitouch gesture (`radial_menu`).
- **Customizable Slices**: Up to 8 slices mapping to Spaces, Window Tiling, Screenshot, Media, or System actions.

### 3. Window Tiling & Drag-to-Edge Snap Areas (`[tiling]`, Optional)
- **95+ Tiling Actions** via `AXUIElement` (with `AXEnhancedUserInterface` workaround for Chrome/Electron/VS Code and 2-pass cross-display resize):
  - **Halves & Multi-Monitor Traversal**: `left` (`⌃⌥←`), `right` (`⌃⌥→`) — repeating `left`/`right` seamlessly traverses across attached displays
  - **Maximize, Corners, Thirds, Fourths, Grid, Center, Restore**: `maximize` (`⌃⌥↩`), `top_left`/`top_right`/`bottom_left`/`bottom_right` (`⌃⌥U/I/J/K`), `first_third` (`⌃⌥D`), `larger`/`smaller` (`⌃⌥=/−`), `move_to_center` (`⌃⌥C`), `restore` (`⌃⌥⌫`)
- **Drag-to-Edge Snap Areas**: Drag any window to a screen edge/corner for a translucent Apple-blue preview and release to snap.

### 4. Automatic BSP & Stack Tiling (`[bsp]`, Optional)
- Per-display binary space partitioning (`bsp`), `stack`, and `float` layouts (`yabai` + `skhd` style, no SIP disable required).
- Configurable per-edge screen padding, `window_gap`, `split_ratio`, `focus_follows_mouse`, `float_apps`, and vim-style hotkeys (`opt+h/j/k/l` focus, `opt+shift+h/j/k/l` swap, `opt+r` rotate, `opt+t` float, `opt+m` cycle layout).

### 5. Trackpad Multitouch Gestures (`[trackpad]`, Optional)
- **48 Gestures** via lazy-loaded `MultitouchSupport.framework`: corner taps/clicks, 2-finger edge swipes, TipTaps, 3-finger & 4-finger clicks (`click_3` → `middle_click`), taps (`tap_3` → `mission_control`), and swipes.

### 6. On-Demand Screenshot Capture & Annotation Editor (`⌘⇧X`)
- Spawned only when triggered — **0 MB RAM while idle**.
- Area/window/scrolling/GIF capture, unified toolbar annotation editor (arrows, shapes, blur/pixelate, callouts, text, crop + auto-crop borders, pinned overlays), Vision OCR copy, and export popover (PNG/JPG/WebP, live size estimate, 1x/2x/custom scale, presets).

### 7. Unified `Logid.app` + Native SwiftUI GUI + `btop`-Style TUI
- **Single self-contained `Logid.app`**: Bundles both the SwiftUI Settings/Screenshot/Radial app and the tiny C daemon (`Contents/MacOS/logid`), auto-seeds `~/.config/logid-c/config.ini`, prompts to install to `/Applications/Logid.app`, and manages its own `launchd` LaunchAgent.
- **Menu Bar Dropdown** (optional): Battery + layout indicator with quick **Open Settings…**, **Capture Area**, and **Quit Logid Daemon**.
- **Interactive Terminal TUI (`--ui`)**: Zero-dependency `termios` + TrueColor `btop`-style 6-tab config editor.

---

## Quick Start

### Build & Run Unified App
```bash
make app                  # Builds C daemon + AppIcon.icns + SwiftUI GUI -> build/Logid.app
open build/Logid.app      # Opens Settings (prompts to install to /Applications/Logid.app)
```

### CLI & Daemon Commands
```bash
make                                         # Build bare C11 daemon -> build/logid
./build/logid --list                         # Devices, battery, DPI, SmartShift, wheel state
./build/logid --features                     # + full HID++ 2.0 feature table
./build/logid --ui [-c config.ini.example]   # Launch btop-style config TUI
./build/logid --tile left                    # One-shot window tiling action
./build/logid --bsp reflow                   # One-shot BSP/Stack tiling action
./build/logid --apply -c config.ini.example  # One-shot hardware apply
./build/logid --daemon                       # Foreground daemon (Ctrl+C to stop)
```

### Install / Uninstall from CLI
```bash
make install-app      # Installs /Applications/Logid.app + /usr/local/bin/logid + LaunchAgent
make uninstall-app    # Removes app, symlink, and LaunchAgent
```
Logs are written to `~/Library/Logs/logid-c.log` and `~/Library/Logs/logid-c.err` (timestamps `HH:MM:SS INFO [subsys] ...`).

---

## Configuration (`~/.config/logid-c/config.ini`)
Auto-created on first launch of `Logid.app` from [config.ini.example](config.ini.example). Covers `[mx_master]`, `[mx_keys]`, `[mx_keys_remap]`, `[gestures]`, `[buttons]`, `[tiling]`, `[trackpad]`, `[bsp]`, `[daemon]`, and `[radial]`.

### Available Actions (Buttons, Mouse Gestures & Trackpad)
`mission_control`, `app_expose`, `space_left`, `space_right`, `space_next_loop`, `browser_back`, `browser_forward`, `copy`, `paste`, `smartshift_toggle`, `volume_up`, `volume_down`, `volume_mute`, `media_play`, `media_next`, `media_prev`, `middle_click`, `launchpad`, `radial_menu`, `none`

---

## macOS Permissions
Grant in **System Settings → Privacy & Security** for `Logid.app`:
- **Accessibility**: Window tiling, snap areas, global hotkeys, Space cycling
- **Input Monitoring**: Logitech HID++ mouse & keyboard control
- **Screen Recording**: Area screenshot capture & editor

The **Daemon** tab in `Logid.app` shows live permission status with one-click deep links to each pane.

---

## License
**Proprietary — All Rights Reserved.** This project is **not open source**. Redistribution, modification, or commercial use without explicit permission from the author is prohibited.
