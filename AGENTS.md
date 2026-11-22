# AGENTS.md

Guide for AI agents and contributors working on **logid-c**: a small, zero-dependency C11 macOS daemon that configures Logitech MX Master mice and MX Keys keyboards over HID++ 2.0. It replaces the background agent of OpenLogi.app (`openlogi-agent`, a Rust binary) for these two device families.

## Ground rules
- **C11 + macOS system frameworks only** (`IOKit`, `CoreFoundation`, `CoreGraphics`, `ApplicationServices`). No third-party libraries, no Objective-C, no Swift, no build systems beyond `make`.
- **Surgical changes.** Match the existing style (4-space indent, `snake_case`, `module_verb_noun()` names, `static` for file-local). Don't reformat or refactor code you weren't asked to touch.
- **Simplicity first.** Implement the HID++ feature you need, nothing speculative.
- **Never claim hardware behavior you haven't observed.** Mark untested paths as such (see *Verification status*).
- **Commit after each working change** with a one-line imperative message. Never commit `build/`.

## Build, run, verify
```bash
make                                   # -> build/logid (auto-signed with "Logid-C Dev" if present)
./build/logid --list                   # devices, battery, DPI, SmartShift, wheel state
./build/logid --features               # + full HID++ feature table
./build/logid --apply  -c config.ini.example   # one-shot apply
./build/logid --daemon -c config.ini.example   # foreground daemon (Ctrl+C to stop)
make install / make uninstall          # launchd agent com.logid-c.agent (logs: /tmp/logid-c.{log,err})
```
- **Before testing, quit OpenLogi** (its `org.openlogi.agent.service` LaunchAgent has `KeepAlive`). Two agents diverting the same buttons will fight.
- **Verification loop for any device change:** `make` → `./build/logid --apply -c config.ini.example` → `./build/logid --list`, then read back the state you wrote. For button/gesture work, run `--daemon` and watch the `[reprog] Triggering action N` lines.
- The build must stay warning-free except the 2 known `IOHIDPostEvent` deprecations.

## Layout
| File | Layer | Responsibility |
|---|---|---|
| `src/hid_transport.{c,h}` | Transport | IOHIDManager discovery, private `IOHIDDeviceCreate` handle per endpoint, per-endpoint pthread + CFRunLoop, RX ring, request/reply exchange, unsolicited-event callback |
| `src/hidpp.{c,h}` | Protocol | HID++ 2.0 framing, Root ping / feature-index lookup, FeatureSet enumeration, device name/type, battery |
| `src/mx_master.{c,h}` | Device | DPI `0x2201`, SmartShift `0x2110`/`0x2111`, HiResWheel `0x2121`, Thumbwheel `0x2150`, ChangeHost `0x1814` |
| `src/mx_keys.{c,h}` | Device | Fn inversion `0x40A3`/`0x40A2`/`0x40A0`, Backlight `0x1982`/`0x1983`, MultiPlatform `0x4531`, DisableKeys `0x4521` |
| `src/reprog.{c,h}` | Runtime | ReprogControlsV4 `0x1B04` CID diversion, gesture RawXY state machine, diverted thumbwheel → volume |
| `src/inject.{c,h}` | Runtime | Action enum + parser, CGEvent keyboard shortcuts, NX aux keys (volume/media), `space_next_loop` |
| `src/config.{c,h}` | Config | INI parser (`~/.config/logid-c/config.ini`), `has_*` flags mean "user set this" |
| `src/main.c` | Daemon | CLI, apply/probe, daemon reload, sleep/wake (`IORegisterForSystemPower`), hotplug, scroll `CGEventTap` |

## HID++ domain primer (what the code assumes)
- **Reports:** short `0x10` (7 bytes), long `0x11` (20 bytes). We always send **long** reports.
  `[report_id, dev_idx, feat_idx, (func<<4)|sw_id, params…]`
- **`dev_idx`:** `0xFF` for direct BLE/USB. `1..6` for devices behind a Bolt (`0xC548`) or Unifying (`0xC52B`/`0xC532`) receiver.
- **Feature index ≠ feature ID.** Resolve the ID to a per-device index with Root `0x0000` func `0x00`. Indices differ across models and firmware, so never hard-code them.
- **`sw_id`:** we use `0x0A` for requests. Notifications from the device have `sw_id == 0`.
- **Errors:** HID++ 2.0 `[.., dev, 0xFF, feat_idx, func|sw, err]`. HID++ 1.0 `[.., dev, 0x8F, …]`. In error frames byte 3 is the *feature index*, not func|sw.
- **Diversion is volatile.** `0x1B04` CID diversion and `0x2150` thumbwheel diversion reset when the device reconnects, sleeps, or power-cycles. That's why the daemon re-applies on hotplug and wake.
- **CIDs (MX Master):** Middle `0x0052`, Back `0x0053`, Forward `0x0056`, Gesture `0x00C3`, Mode Shift `0x00C4`.
- **ReprogControlsV4 events:** func `0x00` = currently pressed diverted CIDs (up to 4 × BE `uint16`). func `0x01` = RawXY (BE `int16` dx, dy), only while a rawXY-diverted button is held.

## macOS gotchas (learned the hard way, don't regress)
1. **BLE HID++ endpoint:** On BLE, `PrimaryUsagePage` is `0x01`, and the vendor page `0xFF43` only appears in `DeviceUsagePairs`. Discovery must scan the pairs.
2. **Use a private device handle.** Opening the IOHIDManager-owned `IOHIDDeviceRef` caused `IOHIDDeviceSetReport` to fail with `0xE00002CD`. Always open via `IOHIDDeviceCreate(IOHIDDeviceGetService(dev))`.
3. **MX Master 2S over BLE: keep `hires = false`.** Enabling Hi-Res mode without diverting the wheel broke scrolling. Mouse-only scroll reversal is done with the `0x2121` **invert bit in hardware**, so the trackpad direction is untouched.
4. **Mission Control / Spaces shortcuts** need `kCGEventFlagMaskSecondaryFn | kCGEventFlagMaskNumericPad` on arrow keys, posted to `kCGSessionEventTap` with a short key-down hold. Without them, Dock ignores synthetic `Ctrl+←/→/↑`.
5. **IOHIDManager fires the matching callback for already-attached devices** as soon as the run loop starts. `hotplug_cb` debounces reloads within 3 s, so don't remove that.
6. **INI values may carry inline `#`/`;` comments.** The parser strips them before parsing.
7. **TCC permissions** (Accessibility + Input Monitoring) are tied to the code signature. `make` signs with the self-signed **Logid-C Dev** identity and identifier `com.logid-c.agent`, so grants survive rebuilds. **Do not regenerate the certificate** or every grant resets.
8. `space_next_loop` uses the private `CGSCopyManagedDisplaySpaces` via `dlsym`. Treat it as fragile and always keep the `Ctrl+→` fallback.

## Threading model (read before touching runtime code)
- **Main thread:** CFRunLoop with the scroll `CGEventTap`, power notifications, hotplug, and `daemon_reload`.
- **One pthread per endpoint:** its own CFRunLoop delivers `input_report_cb`. Requests (`hid_transport_exchange`) block on a condvar until that thread enqueues the reply.
- **Rule:** never issue a HID++ request, `usleep`, or do slow work **from the HID callback thread**. The reply can't arrive while you block the thread that delivers it, so the call deadlocks until it times out.
- **Rule:** never block the main run loop for more than about 1 s, or macOS disables the event tap.
- These rules are currently violated in places. See *Known defects*.

## Adding things
- **New action:** add an enum to `inject.h` → name in `action_parse` → behavior in `inject_action` → document it in `config.ini.example` and `README.md`.
- **New HID++ setting:** add the feature ID to `hidpp.h` (and `hidpp_feature_name`) → a setter in `mx_master.c`/`mx_keys.c` that resolves the index, then calls `hidpp20_request` → a `has_x` + value pair in `config.h`/`config.c` → apply it in `main.c:apply_to_device` → verify it reads back with `--list`.
- **New button:** add the CID to `reprog.h` → divert it in `reprog_setup` → dispatch it in `reprog_on_report` → add a config key under `[buttons]`.

## Verification status
| Area | Status |
|---|---|
| MX Master 2S over BLE: discovery, ping, name, battery, DPI, SmartShift, HiResWheel invert, Gesture/Mode Shift diversion, gestures, `space_next_loop`, Mission Control | **Verified on hardware** |
| Thumb wheel → volume (2S, via CGEventTap) | Built, partially exercised |
| MX Master 3/3S (`0x2111`, `0x2150` diversion) | **Untested** |
| MX Keys (all of `mx_keys.c`) | **Untested**; backlight param layout is likely wrong |
| Bolt / Unifying receivers | **Untested** |

## Known defects (prioritized)
Full write-up is in the code review. Fix in this order:
1. **Data race:** `on_hidpp_event` (HID thread) reads `g_reprog[]` while `daemon_reload` (main thread) frees and rewrites it. `event_cb` is read unlocked.
2. **`smartshift_toggle` self-deadlock:** it issues HID++ requests from the HID callback thread, so every call times out.
3. **Event tap never re-enabled** after `kCGEventTapDisabledByTimeout`, and the main run loop blocks for seconds (`usleep` + BLE I/O) on wake and hotplug.
4. **No un-divert on exit:** buttons stay dead after `logid` stops.
5. HID++ 2.0 error frames whose feature index has a zero low nibble get misrouted as events.
6. `pthread_cond_timedwait` uses the wall clock (wake/NTP jumps). Use `pthread_cond_timedwait_relative_np`.
7. `CFRunLoopStop` race in `hid_transport_close`. Non-async-signal-safe `handle_signal`. No per-endpoint request mutex.
8. The thumb-wheel tap path also hijacks Shift+wheel and any mouse's horizontal scroll, with no step accumulation.
9. Config has no range clamping, and unknown action names fall back to `none` silently.

## Testing guidance
There is no test suite yet. Good first tests need no hardware: `config_load` on fixture INI files, the reply-matching logic, and `reprog_on_report` driven by synthetic report byte arrays. Keep tests in `tests/` as plain C with a `make test` target, still with no dependencies.
