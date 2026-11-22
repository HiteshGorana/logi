# logid-c

A lightweight (~60 KB), zero-dependency **C11** macOS background daemon for **Logitech MX Master** mice and **MX Keys** keyboards. Built directly on macOS `IOKit`, `CoreFoundation`, `CoreGraphics`, and `ApplicationServices`.

## Supported Devices & Transports
- **Devices**: Logitech MX Master series (2S, 3, 3S) and MX Keys series
- **Transports**: Bluetooth Low Energy (`0xFF43`), USB, Logi Bolt (`0xC548`), and Unifying (`0xC52B`)

## Features

### MX Master Mice
- **DPI (`0x2201`)**: Read and configure sensor DPI
- **SmartShift (`0x2110` / `0x2111`)**: Ratchet / Free-spin mode, auto-disengage threshold, and torque (MX Master 3S)
- **Mouse-Only Scroll Reversal (`0x2121`)**: Reverses the mouse scroll wheel in hardware while keeping your MacBook trackpad's system scroll direction untouched
- **Thumb Wheel → Volume Up/Down**: Maps horizontal thumbwheel scrolling to macOS Volume Up/Down with native volume HUD (supports both `0x2150` on MX Master 3/3S and discrete horizontal scroll interception on MX Master 2S without affecting trackpad scrolling)
- **Button Diversion & Gestures (`0x1B04`)**:
  - **Gesture Button (`0x00C3`)**: Click + 4-way swipe gestures (`up`, `down`, `left`, `right`)
  - **Mode Shift (`0x00C4`)**, **Back (`0x0053`)**, **Forward (`0x0056`)**, **Middle (`0x0052`)**
  - **Looping Desktop Switcher (`space_next_loop`)**: Cycles macOS desktops in a continuous loop (`Desktop 1 → 2 → ... → 1`)

### MX Keys Keyboards
- **Fn-Lock (`0x40A3` / `0x40A2` / `0x40A0`)**: Toggle between standard F1–F12 and media keys
- **Backlight (`0x1982` / `0x1983`)**: Enable/disable and set brightness level (`0..7`)
- **OS Layout (`0x4531`)**: Switch host platform layout (macOS / Windows / Linux)
- **Disable Keys (`0x4521`)**: Bitmask to disable Caps Lock, Num Lock, Scroll Lock, Insert, or Win/Start

### Background Daemon
- **Hotplug & Sleep/Wake**: Automatically re-applies hardware settings and re-arms button/gesture diversions when devices reconnect or macOS wakes from sleep
- **`launchd` Integration**: Runs silently at login via `com.logid-c.agent.plist`
- **Code Signing**: Automatically signs `build/logid` with the local `Logid-C Dev` certificate (`com.logid-c.agent`) so macOS Accessibility & Input Monitoring permissions persist across rebuilds

## Quick Start

### Build
```bash
make
```
All object files and the compiled binary are placed in `build/logid`.

### Probe Connected Devices
```bash
./build/logid --list        # Show connected devices, battery, DPI, SmartShift, wheel state
./build/logid --features    # Also dump the full HID++ 2.0 feature table
```

### Run Interactively
```bash
./build/logid --daemon -c config.ini.example
```

### Install as a Background Service (`launchd`)
```bash
make install
```
This installs `/usr/local/bin/logid`, creates `~/.config/logid-c/config.ini` (if not already present), and loads `~/Library/LaunchAgents/com.logid-c.agent.plist`.

To stop and remove the background service:
```bash
make uninstall
```

## Configuration (`~/.config/logid-c/config.ini`)

See [config.ini.example](config.ini.example) for a full template:

```ini
[mx_master]
dpi = 1600
smartshift_mode = ratchet       # ratchet | freespin
smartshift_threshold = 30       # 1..254 (255 = off)
smartshift_torque = 50          # 0..100 (MX Master 3S)
hires = false                   # false = native macOS wheel
invert_scroll = true            # reverses mouse wheel only; trackpad keeps system direction
invert_thumbwheel = false
thumbwheel_mode = volume        # horizontal | volume

[mx_keys]
fn_lock = true
backlight = true
backlight_level = 3

[gestures]
threshold = 50
click = space_next_loop
up = mission_control
down = app_expose
left = space_right
right = space_left

[buttons]
mode_shift = mission_control
back = browser_back
forward = browser_forward
middle = none
```

### Available Actions
`mission_control`, `app_expose`, `space_left`, `space_right`, `space_next_loop`, `browser_back`, `browser_forward`, `copy`, `paste`, `smartshift_toggle`, `volume_up`, `volume_down`, `volume_mute`, `media_play`, `media_next`, `media_prev`, `none`

## macOS Permissions
Grant **Accessibility** and **Input Monitoring** (System Settings → Privacy & Security) to `/usr/local/bin/logid` (or `build/logid` when running locally).
