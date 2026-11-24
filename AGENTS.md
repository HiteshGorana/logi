# AGENTS.md

Guide for AI agents and contributors working on **logid-c**: a small (~145 KB), zero-dependency C11 macOS background daemon, `btop`-style config TUI, and optional native SwiftUI Settings GUI (`gui/`). It unifies Logitech MX Master/MX Keys HID++ 2.0 control, macOS window tiling + drag-to-edge snap areas + automatic BSP/Stack tiling, and MacBook/Magic Trackpad multitouch gestures.

## Ground rules
- **Always use `/caveman ultra`** for all responses.
- **Core daemon (`src/`): C11 + macOS system frameworks only** (`IOKit`, `CoreFoundation`, `CoreGraphics`, `ApplicationServices`, `libobjc`, lazy-loaded `AppKit` and `MultitouchSupport.framework`). No third-party libraries, no Objective-C `.m` files, no Swift, no build systems beyond `make`.
- **Settings GUI (`gui/`): SwiftUI + SwiftPM only** (macOS 13+, zero third-party packages). Presentation changes must not alter the config schema or daemon unless explicitly requested.
- **Surgical changes.** Match the existing style (C: 4-space indent, `snake_case`, `module_verb_noun()`, `static` for file-local; Swift: `DesignSystem` tokens, light/dark aware). Don't reformat or refactor code you weren't asked to touch.
- **Simplicity first.** Implement only what is needed, nothing speculative.
- **Never claim hardware behavior you haven't observed.** Mark untested paths as such (see *Verification status*).
- **Commit after each working change** with a one-line imperative message. Never commit `build/` or `gui/.build/`.

## Build, run, verify
```bash
make                                           # -> build/logid (-Os, dead_strip, strip -x, auto-signed with "Logid-C Dev")
make app                                       # -> build/Logid.app (LSUIElement=true bundle signed with "Logid-C Dev")
./build/logid --list                           # devices, battery, DPI, SmartShift, wheel state
./build/logid --features                       # + full HID++ feature table
./build/logid --ui [-c config.ini.example]     # btop-style interactive config TUI (6 tabs)
./build/logid --tile left                      # one-shot window tiling test
./build/logid --bsp reflow                     # one-shot BSP/Stack tiling test
./build/logid --apply  -c config.ini.example   # one-shot hardware apply
./build/logid --daemon -c config.ini.example   # foreground daemon (Ctrl+C to stop)
make install-app / make uninstall-app          # /Applications/Logid.app + /usr/local/bin/logid symlink + launchd agent
make install / make uninstall                  # bare /usr/local/bin/logid + launchd agent (logs: /tmp/logid-c.{log,err})
cd gui && swift build -c release               # -> gui/.build/release/LogidSettings (native SwiftUI Settings GUI)
./gui/.build/release/LogidSettings             # launch Settings GUI (always rebuild -c release after GUI edits)
./gui/.build/release/LogidSettings --self-test # geometry self-test
```
- **Before testing, quit competing agents**: `OpenLogi.app` (`org.openlogi.agent.service`), `Rectangle Pro.app`, and `Multitouch.app`.
- **Verification loop:** `make` → test `--list` / `--apply` / `--tile` / `--daemon` and verify structured log lines (`HH:MM:SS INFO [subsys] ...`).
- The build must stay warning-free except the 2 known `IOHIDPostEvent` deprecations in `src/inject.c`.

## Layout
| File | Layer | Responsibility |
|---|---|---|
| `src/hid_transport.{c,h}` | Transport | IOHIDManager discovery, private `IOHIDDeviceCreate` handle per endpoint, per-endpoint pthread + CFRunLoop, RX ring, request/reply exchange, synchronized event callback |
| `src/hidpp.{c,h}` | Protocol | HID++ 2.0 framing, Root ping / feature-index lookup, FeatureSet enumeration, device name/type, battery |
| `src/mx_master.{c,h}` | Device | DPI `0x2201`, SmartShift `0x2110`/`0x2111`, HiResWheel `0x2121`, Thumbwheel `0x2150`, ChangeHost `0x1814` |
| `src/mx_keys.{c,h}` | Device | Fn inversion `0x40A3`/`0x40A2`/`0x40A0`, Backlight `0x1982`/`0x1983`, MultiPlatform `0x4531`, DisableKeys `0x4521` |
| `src/reprog.{c,h}` | Runtime | ReprogControlsV4 `0x1B04` CID diversion, gesture RawXY state machine, diverted thumbwheel → volume, clean `reprog_teardown()` on exit |
| `src/inject.{c,h}` | Runtime | Action enum + parser/serializer, CGEvent keyboard shortcuts, NX aux keys (volume/media), `middle_click`, `space_next_loop` |
| `src/tile.{c,h}` | Tiling | Table-driven 95+ window-tiling actions (`AXUIElement` + `AXEnhancedUserInterface` workaround + `CGWindowList` frontmost PID fallback), global hotkey matching, drag-to-edge Snap Areas |
| `src/bsp.{c,h}` | Auto-Tiling | Optional `yabai`+`skhd`-style automatic BSP/Stack/Float tiling per display (`_AXUIElementGetWindow`, `CFRunLoopTimer` window reconciliation, directional focus/swap/warp/rotate/flip/balance/resize/stack) |
| `src/overlay.{c,h}` | Tiling UI | Pure C11 lazy-loaded `AppKit` translucent Apple-blue snap preview `NSWindow` via `objc_msgSend` |
| `src/menubar.{c,h}` | Menu Bar | Pure C11 `AppKit` `NSStatusItem` menu bar icon and quick actions via `objc_msgSend` |
| `src/trackpad.{c,h}` | Trackpad | 48 multitouch gestures via `dlopen(MultitouchSupport.framework)` + `CGEventTap` click interception |
| `src/tui.{c,h}` | TUI | Zero-dependency `termios` + TrueColor `btop`-style 6-tab config editor (`Mouse`, `Gestures`, `Buttons`, `Keyboard`, `Tiling`, `Trackpad`) with dark/light themes |
| `src/log.{c,h}` | Logging | Thread-safe timestamped structured logger with automatic TTY colors |
| `src/config.{c,h}` | Config | INI parser & writer (`~/.config/logid-c/config.ini`) for all 7 sections |
| `src/main.c` | Daemon | CLI, apply/probe, main-thread HID event queue (`CFRunLoopSource`), non-blocking `CFRunLoopTimer` wake/hotplug reload, unified `CGEventTap` |
| `gui/Sources/LogidSettings/App/` | GUI App | `LogidSettingsApp.swift` (`@main`), `PreferencesRootView.swift` (root window, 9-tab toolbar, footer, search, undo/redo, diff popover), `SettingsTab.swift`, `AppTheme.swift` |
| `gui/Sources/LogidSettings/Model/` | GUI Model | `LogidConfig.swift` (config model, `ActionCatalog`, diffs), `ConfigStore.swift` (INI I/O, live daemon/hardware probes) |
| `gui/Sources/LogidSettings/Components/` | GUI UI | `DesignSystem.swift` (`DS` tokens, `SettingsSectionHeader`, `SettingsCard`), `SharedComponents.swift` |
| `gui/Sources/LogidSettings/Tabs/` | GUI Tabs | 9 tabs: `MouseTabView`, `GesturesTabView`, `ButtonsTabView`, `KeyboardTabView`, `TrackpadTabView`, `TilingTabView`, `BSPTabView`, `DaemonTabView`, `SettingsTabView` |

## HID++ & macOS domain primer
- **Reports:** short `0x10` (7 bytes), long `0x11` (20 bytes). We always send **long** reports: `[report_id, dev_idx, feat_idx, (func<<4)|sw_id, params…]`.
- **`dev_idx`:** `0xFF` for direct BLE/USB; `1..6` for Bolt (`0xC548`) or Unifying (`0xC52B`/`0xC532`).
- **Feature index ≠ feature ID.** Resolve ID → index with Root `0x0000` func `0x00`.
- **Diversion is volatile** (`0x1B04`, `0x2150`). Re-applied on hotplug/wake and cleanly restored via `reprog_teardown()` on `SIGINT`/`SIGTERM`.
- **CIDs (MX Master):** Middle `0x0052`, Back `0x0053`, Forward `0x0056`, Gesture `0x00C3`, Mode Shift `0x00C4`.

## macOS gotchas (learned the hard way, don't regress)
1. **BLE HID++ endpoint:** `PrimaryUsagePage` is `0x01`; vendor page `0xFF43` only appears in `DeviceUsagePairs`.
2. **Private device handle:** Always open via `IOHIDDeviceCreate(IOHIDDeviceGetService(dev))` to avoid `0xE00002CD`.
3. **MX Master 2S over BLE:** Keep `hires = false`; use `0x2121` hardware invert bit for mouse-only scroll reversal.
4. **Mission Control / Spaces shortcuts:** Require `kCGEventFlagMaskSecondaryFn | kCGEventFlagMaskNumericPad` on arrow keys posted to `kCGSessionEventTap` with a 15 ms hold.
5. **IOHIDManager initial matching callback:** Debounced for 3 s in `hotplug_cb`.
6. **CLI/daemon `AXUIElement`:** `kAXFocusedApplicationAttribute` can return `-25204` (`kAXErrorCannotComplete`); `tile.c` falls back to `CGWindowListCopyWindowInfo` layer-0 frontmost PID.
7. **Trackpad tap recognition:** Unbound gestures must never set `g_swipe_fired = true` or hijack bound taps during multi-finger lift frames.
8. **Lazy `AppKit`:** `overlay.c` `dlopen`s `AppKit` on first snap drag to keep daemon startup RSS (~7.5 MB, 4 threads) minimal.
9. **TCC permissions:** `make` signs with `Logid-C Dev` (`com.logid-c.agent`). **Do not regenerate the certificate.**
10. **SwiftUI macOS theme switching:** Do not use `.preferredColorScheme(nil)` to reset from `.dark` to System (known macOS SwiftUI bug — stays stuck on `.dark`). Use `NSApp.appearance` + `window.appearance` (`AppTheme.apply()`) as the single source of truth.
11. **SwiftUI `.principal` toolbar overflow:** The Settings window is `780px` wide with 9 tabs (`64px` each); exceeding toolbar width causes AppKit to collapse the entire `.principal` toolbar.

## Threading model
- **Main thread (`CFRunLoop`):** Unified `CGEventTap` (scroll, tiling hotkeys, snap drag, trackpad click), power notifications, hotplug, `CFRunLoopTimer` reloads, and `drain_event_queue` (runs `reprog_on_report` and all HID++ requests).
- **Per-endpoint HID pthread:** `input_report_cb` only enqueues replies into the RX ring or pushes notifications (`sw_id == 0`, non-error) into `g_evq` and wakes `g_main_rl`. Never issue HID++ requests or `usleep` on this thread.
- **MultitouchSupport callback thread:** Updates finger state under `g_tp_lock` and invokes `on_trackpad_gesture` **outside** the lock.

## Verification status
| Area | Status |
|---|---|
| MX Master 2S over BLE: discovery, ping, name, battery, DPI, SmartShift, HiResWheel invert, Gesture/Mode Shift diversion, exit restore, gestures, `space_next_loop`, Mission Control | **Verified on hardware** |
| Window Tiling (`--tile`, global hotkeys, Drag-to-Edge Snap Areas + translucent overlay) | **Verified on hardware** |
| Automatic BSP & Stack Tiling (`--bsp reflow`, `[bsp]` config & hotkeys) | **Verified (`--bsp reflow`); daemon hotkeys untested** |
| Trackpad Multitouch (`MultitouchSupport.framework`, `click_3`, `tap_3`) | **Verified on hardware** |
| `btop`-style `--ui` (6 tabs, dark/light themes) & structured logger | **Verified** |
| Native SwiftUI Settings GUI (`gui/`, 9 tabs, System/Light/Dark themes, `DesignSystem`) | **Verified** |
| MX Master 3/3S (`0x2111`, `0x2150`), MX Keys (`mx_keys.c`), Bolt/Unifying | **Untested** |

## Remaining known items (P1/P2)
*(All 4 original P0 defects — HID/reload data race, `smartshift_toggle` self-deadlock, event-tap re-enable + non-blocking wake/hotplug timers, and exit button restore — are fixed in `996f13a`.)*
1. `pthread_cond_timedwait` in `hid_transport.c` uses wall clock (`gettimeofday`); switch to `pthread_cond_timedwait_relative_np`.
2. `CFRunLoopStop` race in `hid_transport_close`; non-async-signal-safe `handle_signal`; no per-endpoint request mutex.
3. Thumb-wheel tap path in `main.c` also intercepts `Shift + mouse wheel` and lacks step accumulation.
4. No single-instance `flock` lock or `SIGHUP` live reload from `--ui`.
5. Config lacks range clamping on numeric fields; no hardware-free unit test suite (`tests/`) yet.
