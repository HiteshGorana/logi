# AGENTS.md

Guide for AI agents and contributors working on **logid-c**: an open-source, ultra-lightweight (~180 KB binary, ~3.5–6.3 MB RAM), zero-dependency **C11** macOS background daemon + `btop`-style TUI + unified native **SwiftUI** app (`Logid.app`). It is designed as a modular suite of essential macOS mini-apps (Logitech MX Master/MX Keys HID++ 2.0 control, Window Tiling + Drag-to-Edge Snap Areas, Automatic BSP/Stack Tiling, Trackpad Multitouch Gestures, and On-Demand Screenshot Capture & Annotation Editor) where **disabled modules cost zero CPU and zero RAM**.

## Ground rules
- **Always use `/caveman ultra`** for all responses.
- **Core daemon (`src/`): C11 + macOS system frameworks only** (`IOKit`, `CoreFoundation`, `CoreGraphics`, `ApplicationServices`, `libobjc`, lazy-loaded `AppKit` and `MultitouchSupport.framework`). No third-party libraries, no Objective-C `.m` files, no Swift, no build systems beyond `make`.
- **Settings & On-Demand Mini-Apps GUI (`gui/`): SwiftUI + SwiftPM only** (macOS 13+, zero third-party packages). Presentation changes must not alter the config schema or daemon unless explicitly requested.
- **Zero-cost-when-disabled rule (critical for all new mini-apps):**
  1. Every mini-app/module MUST have an explicit enable/disable toggle in `config.ini` and the GUI.
  2. When disabled: **do not** register its `CGEventTap` event mask bits (`desired_scroll_mask()` / `desired_passive_mask()` in `src/main.c`), **do not** start its `CFRunLoopTimer` or spawn pthreads, and **do not** `dlopen` heavy frameworks (`AppKit`, `MultitouchSupport`, etc.).
  3. Heavy UI mini-apps (e.g. Screenshot editor, Clipboard viewer, Color picker) MUST run **on-demand** via `LogidSettings --<mode>` spawned by the daemon on hotkey/menu click so they use **0 MB RAM** while idle.
- **Surgical changes.** Match the existing style (C: 4-space indent, `snake_case`, `module_verb_noun()`, `static` for file-local; Swift: `DesignSystem` tokens, light/dark aware). Don't reformat or refactor code you weren't asked to touch.
- **Simplicity first.** Implement only what is needed, nothing speculative.
- **Never claim hardware behavior you haven't observed.** Mark untested paths as such (see *Verification status*).
- **Commit after each working change** with a one-line imperative message (unless user asks not to commit). Never commit `build/` or `gui/.build/`.

## Build, run, verify
```bash
make                                           # -> build/logid (-Os, -flto=thin, dead_strip, strip -x, signed)
make app                                       # -> build/Logid.app (unified bundle: LogidSettings + logid + AppIcon.icns + config.ini.example)
open build/Logid.app                           # launch GUI (prompts to install to /Applications when run outside /Applications)
./build/logid --list                           # devices, battery, DPI, SmartShift, wheel state
./build/logid --features                       # + full HID++ feature table
./build/logid --ui [-c config.ini.example]     # btop-style interactive config TUI (6 tabs)
./build/logid --tile left                      # one-shot window tiling test
./build/logid --bsp reflow                     # one-shot BSP/Stack tiling test
./build/logid --apply  -c config.ini.example   # one-shot hardware apply
./build/logid --daemon -c config.ini.example   # foreground daemon (Ctrl+C to stop)
make install-app / make uninstall-app          # /Applications/Logid.app + /usr/local/bin/logid symlink + launchd agent
make install / make uninstall                  # bare /usr/local/bin/logid + launchd agent
cd gui && swift build -c release               # -> gui/.build/release/LogidSettings (native SwiftUI GUI)
./gui/.build/release/LogidSettings --self-test # geometry self-test
./gui/.build/release/LogidSettings --screenshot # on-demand area screenshot capture & editor
```
- **Before testing, quit competing agents**: `OpenLogi.app` (`org.openlogi.agent.service`), `Rectangle Pro.app`, and `Multitouch.app`.
- **Restarting installed launchd daemon:** `launchctl kickstart -k gui/$(id -u)/com.logid-c.agent` (logs: `~/Library/Logs/logid-c.{log,err}`).
- **Verification loop:** `make` / `make app` → `codesign --verify --deep --strict build/Logid.app` → `--self-test` / `--list` / `--daemon`.
- The build must stay warning-free except the 2 known `IOHIDPostEvent` deprecations in `src/inject.c`.

## Layout
| File | Layer | Responsibility |
|---|---|---|
| `src/hid_transport.{c,h}` | Transport | IOHIDManager discovery, private `IOHIDDeviceCreate` handle per endpoint, per-endpoint 128 KB-stack pthread + CFRunLoop, RX ring, request/reply exchange, synchronized event callback |
| `src/hidpp.{c,h}` | Protocol | HID++ 2.0 framing, Root ping / feature-index lookup, FeatureSet enumeration, device name/type, battery |
| `src/mx_master.{c,h}` | Device | DPI `0x2201`, SmartShift `0x2110`/`0x2111`, HiResWheel `0x2121`, Thumbwheel `0x2150`, ChangeHost `0x1814` |
| `src/mx_keys.{c,h}` | Device | Fn inversion `0x40A3`/`0x40A2`/`0x40A0`, Backlight `0x1982`/`0x1983`, MultiPlatform `0x4531` (`os_layout = 1` macOS on MX Keys S), DisableKeys `0x4521` |
| `src/reprog.{c,h}` | Runtime | ReprogControlsV4 `0x1B04` CID diversion, gesture RawXY state machine, diverted thumbwheel → volume, clean `reprog_teardown()` on exit |
| `src/inject.{c,h}` | Runtime | Action enum + parser/serializer, CGEvent keyboard shortcuts, NX aux keys (volume/media), `middle_click`, multi-monitor active-display `space_next_loop` |
| `src/tile.{c,h}` | Tiling | Table-driven 95+ window-tiling actions (`AXUIElement` + `AXEnhancedUserInterface` workaround + 2-pass cross-display resize + multi-monitor repeat `left`/`right` display traversal), global hotkeys, drag-to-edge Snap Areas |
| `src/bsp.{c,h}` | Auto-Tiling | Optional `yabai`+`skhd`-style automatic BSP/Stack/Float tiling per display (`_AXUIElementGetWindow`, coalesced `CFRunLoopTimer` reconciliation, `bsp_needs_mouse_move()`, directional focus/swap/warp/rotate/flip/balance/resize/stack) |
| `src/overlay.{c,h}` | Tiling UI | Pure C11 lazy-loaded `AppKit` translucent Apple-blue snap preview `NSWindow` via `objc_msgSend` |
| `src/menubar.{c,h}` | Menu Bar | Pure C11 lazy-loaded `AppKit` `NSStatusItem` + `NSMenu` (`Open Settings...`, `Capture Area`, `Quit Logid Daemon`) via `objc_msgSend` |
| `src/trackpad.{c,h}` | Trackpad | 48 multitouch gestures via `dlopen(MultitouchSupport.framework)` + `CGEventTap` click interception |
| `src/tui.{c,h}` | TUI | Zero-dependency `termios` + TrueColor `btop`-style 6-tab config editor (`Mouse`, `Gestures`, `Buttons`, `Keyboard`, `Tiling`, `Trackpad`) with dark/light themes |
| `src/log.{c,h}` | Logging | Thread-safe timestamped structured logger with automatic TTY colors |
| `src/config.{c,h}` | Config | INI parser & writer (`~/.config/logid-c/config.ini`) for all 7 sections |
| `src/main.c` | Daemon | CLI, apply/probe, main-thread HID event queue (`CFRunLoopSource`), non-blocking `CFRunLoopTimer` wake/hotplug reload, dynamic minimal-mask active & passive `CGEventTap`s, on-demand GUI/screenshot launcher |
| `scripts/make_icon.swift` | Packaging | Zero-dependency CoreGraphics vector generator for minimalist Anthropic-style `AppIcon.icns` |
| `gui/Sources/LogidSettings/App/` | GUI App | `LogidSettingsApp.swift` (`@main`, `--screenshot`, `--self-test`), `AppInstaller.swift` (move/install to `/Applications`), `PreferencesRootView.swift` (root window, 9-tab toolbar, footer, search, undo/redo, diff popover), `SettingsTab.swift`, `AppTheme.swift` |
| `gui/Sources/LogidSettings/Model/` | GUI Model | `LogidConfig.swift` (config model, `ActionCatalog`, diffs), `ConfigStore.swift` (INI I/O, auto-seed from bundle, sibling binary lookup, LaunchAgent manager, live probes) |
| `gui/Sources/LogidSettings/Components/` | GUI UI | `DesignSystem.swift` (`DS` tokens, `SettingsSectionHeader`, `SettingsCard`), `SharedComponents.swift` |
| `gui/Sources/LogidSettings/Tabs/` | GUI Tabs | 9 tabs: `MouseTabView`, `GesturesTabView`, `ButtonsTabView`, `KeyboardTabView`, `TrackpadTabView`, `TilingTabView`, `BSPTabView`, `DaemonTabView`, `SettingsTabView` |
| `gui/Sources/LogidSettings/Screenshot/` | Mini-App | On-demand area/window/scrolling/GIF capture overlay (`ScreenshotOverlayController`), annotation editor (`ScreenshotEditorView`: unified toolbar, OCR via Vision, copy split button, export popover with presets/scale/auto-crop) |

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
4. **MX Keys S OS layout:** `os_layout = 1` is macOS (`0` is Windows and swaps Cmd/Opt, breaking `Cmd+Space`).
5. **Mission Control / Spaces shortcuts:** Require `kCGEventFlagMaskSecondaryFn | kCGEventFlagMaskNumericPad` on arrow keys posted to `kCGSessionEventTap` with a 15 ms hold.
6. **Multi-monitor Spaces (`space_next_loop`):** Always match `CGSCopyActiveMenuBarDisplayIdentifier` (cursor fallback) against `CGSCopyManagedDisplaySpaces` `"Display Identifier"` — never hardcode `displays[0]`.
7. **Multi-monitor Tiling (`tile.c`):** Repeat `left`/`right` detection must check horizontal bounds only (`rect_horiz_eq`, 24px tolerance) due to Dock/notch height clamp; cross-display `ax_set_frame` must re-apply `Position → Size` after 15 ms if macOS clamps height to the old display.
8. **IOHIDManager initial matching callback:** Debounced for 3 s in `hotplug_cb`.
9. **CLI/daemon `AXUIElement`:** `kAXFocusedApplicationAttribute` can return `-25204` (`kAXErrorCannotComplete`); `tile.c` falls back to `CGWindowListCopyWindowInfo` layer-0 frontmost PID.
10. **Trackpad tap recognition:** Unbound gestures must never set `g_swipe_fired = true` or hijack bound taps during multi-finger lift frames.
11. **Lazy `AppKit` & `LSUIElement`:** `Info.plist` MUST keep `LSUIElement = true` so the bundled `logid` daemon never bounces in the Dock when `AppKit` is `dlopen`ed; `LogidSettings` dynamically calls `setActivationPolicy(.regular)` when opened for Settings.
12. **TCC permissions:** `make` signs with `Logid-C Dev` (`com.logid-c.agent`, ad-hoc fallback). **Do not regenerate the certificate.** Keep both `LogidSettings` and `logid` in `Logid.app/Contents/MacOS/` so macOS groups TCC under one app entry.
13. **SwiftUI macOS theme switching:** Do not use `.preferredColorScheme(nil)` to reset from `.dark` to System. Use `NSApp.appearance` + `window.appearance` (`AppTheme.apply()`) as the single source of truth.
14. **SwiftUI `.principal` toolbar overflow:** The Settings window is `780px` wide with 9 tabs (`64px` each); exceeding toolbar width causes AppKit to collapse the entire `.principal` toolbar.

## Threading model
- **Main thread (`CFRunLoop`):** Minimal-mask active `CGEventTap` (hotkeys; scroll/click only when enabled), minimal-mask listen-only passive `CGEventTap` (snap drag / FFM only when enabled), power notifications, hotplug, `CFRunLoopTimer` reloads, and `drain_event_queue` (runs `reprog_on_report` and all HID++ requests).
- **Per-endpoint HID pthread (128 KB stack):** `input_report_cb` only enqueues replies into the RX ring or pushes notifications (`sw_id == 0`, non-error) into `g_evq` and wakes `g_main_rl`. Never issue HID++ requests or `usleep` on this thread.
- **MultitouchSupport callback thread:** Updates finger state under `g_tp_lock` and invokes `on_trackpad_gesture` **outside** the lock.

## Verification status
| Area | Status |
|---|---|
| MX Master 2S over BLE: discovery, ping, name, battery, DPI, SmartShift, HiResWheel invert, Gesture/Mode Shift diversion, exit restore, gestures, multi-monitor `space_next_loop`, Mission Control | **Verified on hardware** |
| MX Keys S over BLE: discovery, battery, FnLock, `os_layout = 1` (macOS), F-key remaps | **Verified on hardware** |
| Window Tiling (`--tile`, global hotkeys, multi-monitor repeat `left`/`right` traversal, cross-display height resize, Drag-to-Edge Snap Areas + overlay) | **Verified on hardware** |
| Automatic BSP & Stack Tiling (`--bsp reflow`, `[bsp]` config & hotkeys) | **Verified (`--bsp reflow`); daemon hotkeys untested** |
| Trackpad Multitouch (`MultitouchSupport.framework`, `click_3`, `tap_3`) | **Verified on hardware** |
| Unified `Logid.app` bundle (`LogidSettings` + `logid` + `AppIcon.icns`, `AppInstaller`, `LSUIElement`, ~3.5–6.3 MB daemon footprint) | **Verified on hardware** |
| On-demand Screenshot capture, annotation editor, OCR, export popover, auto-crop borders | **Verified** |
| `btop`-style `--ui` (6 tabs, dark/light themes) & structured logger | **Verified** |
| MX Master 3/3S (`0x2111`, `0x2150`), Bolt/Unifying receivers | **Untested** |

## Remaining known items (P1/P2)
1. `pthread_cond_timedwait` in `hid_transport.c` uses wall clock (`gettimeofday`); switch to `pthread_cond_timedwait_relative_np`.
2. `CFRunLoopStop` race in `hid_transport_close`; non-async-signal-safe `handle_signal`; no per-endpoint request mutex.
3. Thumb-wheel tap path in `main.c` also intercepts `Shift + mouse wheel` and lacks step accumulation.
4. Config lacks range clamping on numeric fields; no hardware-free unit test suite (`tests/`) yet.
5. Automated GitHub Releases workflow (universal `arm64`+`x86_64` `.dmg` + Homebrew Cask tap) not yet added.
