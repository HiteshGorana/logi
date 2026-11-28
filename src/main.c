#include "bsp.h"
#include "config.h"
#include "hid_transport.h"
#include "hidpp.h"
#include "log.h"
#include "menubar.h"
#include "mx_keys.h"
#include "mx_master.h"
#include "reprog.h"
#include "tile.h"
#include "trackpad.h"
#include "tui.h"

#include <ApplicationServices/ApplicationServices.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOMessage.h>
#include <IOKit/hid/IOHIDManager.h>
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <time.h>
#include <unistd.h>

#define DAEMON_PID_FILE "/tmp/logid-c.pid"

#define MAX_ENDPOINTS   16
#define MAX_DEVICES     16
#define MAX_FEATURES    64
#define EVENT_QUEUE_CAP 64

typedef struct {
    hid_endpoint_t *ep;
    uint8_t data[HIDPP_LONG_LEN];
    size_t len;
} queued_event_t;

static volatile sig_atomic_t g_stop = 0;
static volatile sig_atomic_t g_sighup = 0;
static int g_last_battery = -1;
static CFRunLoopRef g_main_rl = NULL;
static CFRunLoopSourceRef g_event_src = NULL;
static CFRunLoopTimerRef g_reload_timer = NULL;
static CFRunLoopTimerRef g_perm_timer = NULL;
static CFMachPortRef g_scroll_tap = NULL;
static CFRunLoopSourceRef g_tap_src = NULL;
static CFMachPortRef g_passive_tap = NULL;
static CFRunLoopSourceRef g_passive_tap_src = NULL;
static io_connect_t g_pwr_root = IO_OBJECT_NULL;
static const char *g_config_path = NULL;

/* Thread-safe HID++ event queue (enqueued on HID thread, drained on main thread) */
static pthread_mutex_t g_evq_lock = PTHREAD_MUTEX_INITIALIZER;
static queued_event_t g_evq[EVENT_QUEUE_CAP];
static size_t g_evq_head = 0;
static size_t g_evq_tail = 0;

/* Active daemon state (accessed only on the main thread) */
static hid_endpoint_t *g_eps[MAX_ENDPOINTS];
static size_t g_ep_count = 0;
static reprog_state_t g_reprog[MAX_DEVICES];
static size_t g_reprog_count = 0;
static bool g_thumbwheel_volume = false;
static bool g_thumbwheel_invert = false;
static bool g_invert_mouse_scroll = false;
static bool g_tiling_enabled = false;
static bool g_tiling_snap_areas = false;
static int g_tiling_gap = 0;
static tile_shortcut_t g_tile_shortcuts[TILE_COUNT];
static bool g_trackpad_enabled = false;
static int g_trackpad_count = 0;
static time_t g_last_reload = 0;
static char g_fkey_remaps[12][128];

static int keycode_to_fkey_index(CGKeyCode kc) {
    static const CGKeyCode fkeys[12] = {
        0x7A, 0x78, 0x63, 0x76, 0x60, 0x61,
        0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F
    };
    for (int i = 0; i < 12; i++) {
        if (fkeys[i] == kc) return i;
    }
    return -1;
}

static void on_trackpad_gesture(void *ctx, trackpad_gesture_t g, action_kind_t act) {
    (void)ctx;
    const trackpad_meta_t *m = trackpad_get_meta(g);
    log_info("trackpad", "%s -> %s", m ? m->name : "?", action_name(act));
    inject_action(act);
}

static bool g_reloading = false;

extern char **environ;
static pid_t g_screenshot_pid = 0;
static pid_t g_radial_pid = 0;
static bool g_radial_enabled = false;
static tile_shortcut_t g_radial_shortcut;

static bool find_gui_binary(char *out, size_t out_sz) {
    char exe_path[1024];
    uint32_t sz = sizeof(exe_path);

    if (_NSGetExecutablePath(exe_path, &sz) == 0) {
        char *slash = strrchr(exe_path, '/');
        if (slash) {
            *slash = '\0';
            snprintf(out, out_sz, "%s/LogidSettings", exe_path);
            if (access(out, X_OK) == 0) return true;
            snprintf(out, out_sz, "%s/../gui/.build/release/LogidSettings", exe_path);
            if (access(out, X_OK) == 0) return true;
        }
    }
    if (access("/Applications/Logid.app/Contents/MacOS/LogidSettings", X_OK) == 0) {
        snprintf(out, out_sz, "/Applications/Logid.app/Contents/MacOS/LogidSettings");
        return true;
    }
    return false;
}

static void launch_screenshot_tool(void) {
    if (g_screenshot_pid > 0 && kill(g_screenshot_pid, 0) == 0) {
        log_info("screenshot", "capture already active (pid=%d); ignoring", (int)g_screenshot_pid);
        return;
    }
    g_screenshot_pid = 0;

    char chosen[1280];
    if (!find_gui_binary(chosen, sizeof(chosen))) {
        log_warn("screenshot", "LogidSettings binary not found");
        return;
    }

    signal(SIGCHLD, SIG_IGN);
    char *argv[] = { chosen, "--screenshot", NULL };
    pid_t pid = 0;
    int rc = posix_spawn(&pid, chosen, NULL, NULL, argv, environ);
    if (rc != 0) {
        log_warn("screenshot", "posix_spawn failed: %d", rc);
    } else {
        g_screenshot_pid = pid;
        log_info("screenshot", "launched capture (pid=%d)", (int)pid);
    }
}

static void launch_radial_menu(void) {
    if (g_radial_pid > 0 && kill(g_radial_pid, 0) == 0) {
        kill(g_radial_pid, SIGTERM);
        g_radial_pid = 0;
        return;
    }
    g_radial_pid = 0;

    char chosen[1280];
    if (!find_gui_binary(chosen, sizeof(chosen))) {
        log_warn("radial", "LogidSettings binary not found");
        return;
    }

    signal(SIGCHLD, SIG_IGN);
    char *argv[] = { chosen, "--radial", NULL };
    pid_t pid = 0;
    int rc = posix_spawn(&pid, chosen, NULL, NULL, argv, environ);
    if (rc != 0) {
        log_warn("radial", "posix_spawn failed: %d", rc);
    } else {
        g_radial_pid = pid;
        log_info("radial", "launched radial menu (pid=%d)", (int)pid);
    }
}

static void launch_settings_app(void) {
    char chosen[1280];
    if (!find_gui_binary(chosen, sizeof(chosen))) {
        log_warn("menubar", "LogidSettings binary not found");
        return;
    }

    signal(SIGCHLD, SIG_IGN);
    const char *suffix = "/Contents/MacOS/LogidSettings";
    size_t len = strlen(chosen);
    size_t slen = strlen(suffix);
    pid_t pid = 0;
    if (len > slen && strcmp(chosen + len - slen, suffix) == 0) {
        chosen[len - slen] = '\0';
        char *argv[] = { "/usr/bin/open", chosen, NULL };
        (void)posix_spawn(&pid, "/usr/bin/open", NULL, NULL, argv, environ);
    } else {
        char *argv[] = { chosen, NULL };
        (void)posix_spawn(&pid, chosen, NULL, NULL, argv, environ);
    }
}

static void on_menubar_action(menubar_action_t action) {
    switch (action) {
    case MENUBAR_ACTION_SETTINGS:
        launch_settings_app();
        break;
    case MENUBAR_ACTION_CAPTURE:
        launch_screenshot_tool();
        break;
    case MENUBAR_ACTION_QUIT:
        g_stop = 1;
        if (g_main_rl) CFRunLoopStop(g_main_rl);
        break;
    }
}

static CGEventRef scroll_tap_cb(CGEventTapProxy proxy, CGEventType type,
                                CGEventRef event, void *refcon) {
    (void)proxy;
    (void)refcon;
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (g_reloading) return event;
        if (g_scroll_tap) {
            log_warn("daemon", "Event tap disabled by macOS; re-enabling");
            CGEventTapEnable(g_scroll_tap, true);
        }
        return event;
    }
    if (type == kCGEventLeftMouseDown) {
        if (g_trackpad_enabled && trackpad_handle_left_click()) {
            return NULL; /* swallow native left click when 3/4-finger or corner click matched */
        }
        return event;
    }
    if (type == kCGEventKeyDown) {
        CGKeyCode kc = (CGKeyCode)CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        CGEventFlags fl = CGEventGetFlags(event);
        const CGEventFlags mods = kCGEventFlagMaskCommand | kCGEventFlagMaskControl |
                                  kCGEventFlagMaskAlternate | kCGEventFlagMaskShift;
        if (kc == 7 /* kVK_ANSI_X */ &&
            (fl & mods) == (kCGEventFlagMaskCommand | kCGEventFlagMaskShift)) {
            if (CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat) != 0) {
                return NULL;
            }
            log_info("screenshot", "Capture Area (Cmd+Shift+X)");
            launch_screenshot_tool();
            return NULL;
        }
        if (g_radial_enabled && g_radial_shortcut.enabled) {
            uint32_t m = 0;
            if (fl & kCGEventFlagMaskControl)   m |= TILE_MOD_CTRL;
            if (fl & kCGEventFlagMaskAlternate) m |= TILE_MOD_OPT;
            if (fl & kCGEventFlagMaskShift)     m |= TILE_MOD_SHIFT;
            if (fl & kCGEventFlagMaskCommand)   m |= TILE_MOD_CMD;
            if (kc == g_radial_shortcut.keycode && m == g_radial_shortcut.mods) {
                if (CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat) != 0) {
                    return NULL;
                }
                launch_radial_menu();
                return NULL;
            }
        }
        if ((fl & mods) == 0) {
            int fidx = keycode_to_fkey_index(kc);
            if (fidx >= 0 && g_fkey_remaps[fidx][0]) {
                const char *act = g_fkey_remaps[fidx];
                if (strncasecmp(act, "exec:", 5) == 0) {
                    log_info("fkey", "F%d -> exec %s", fidx + 1, act + 5);
                    inject_shell_command(act + 5);
                } else if (strncasecmp(act, "shortcut:", 9) == 0) {
                    log_info("fkey", "F%d -> shortcut %s", fidx + 1, act + 9);
                    inject_shortcut(act + 9);
                } else {
                    action_kind_t ak = action_parse(act);
                    if (ak != ACTION_NONE) {
                        log_info("fkey", "F%d -> %s", fidx + 1, action_name(ak));
                        inject_action(ak);
                    }
                }
                return NULL;
            }
        }
        if (bsp_is_active()) {
            bsp_action_t bact = bsp_match_keydown(kc, fl);
            if (bact != BSP_ACT_NONE) {
                log_info("bsp", "%s", bsp_action_name(bact));
                bsp_execute(bact);
                if (bact == BSP_ACT_TOGGLE_LAYOUT) {
                    menubar_update(g_last_battery, bsp_is_active(), bsp_layout_name(bsp_get_layout()));
                }
                return NULL;
            }
        }
        if (g_tiling_enabled) {
            tile_action_t act = tile_match_keydown(kc, fl, g_tile_shortcuts);
            if (act != TILE_NONE) {
                const tile_meta_t *m = tile_get_meta(act);
                log_info("tile", "%s", m ? m->name : "?");
                tile_execute(act, g_tiling_gap);
                return NULL; /* swallow matched tiling hotkey */
            }
        }
        return event;
    }
    if (type == kCGEventScrollWheel) {
        /* Only touch discrete mouse scroll wheels (trackpad has IsContinuous == 1) */
        int64_t is_continuous = CGEventGetIntegerValueField(event, kCGScrollWheelEventIsContinuous);
        if (!is_continuous) {
            if (g_thumbwheel_volume) {
                int64_t h_delta = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis2);
                if (h_delta != 0) {
                    if (g_thumbwheel_invert) h_delta = -h_delta;
                    inject_action(h_delta > 0 ? ACTION_VOLUME_UP : ACTION_VOLUME_DOWN);
                    return NULL; /* swallow horizontal scroll */
                }
            }
            if (g_invert_mouse_scroll) {
                int64_t d1 = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1);
                int64_t p1 = CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1);
                double f1  = CGEventGetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis1);
                if (d1 != 0 || p1 != 0 || f1 != 0.0) {
                    CGEventSetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1, -d1);
                    CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1, -p1);
                    CGEventSetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis1, -f1);
                }
            }
        }
    }
    return event;
}

/* Listen-only tap: WindowServer never waits on this callback, so snap-area AX IPC
   and BSP focus-follows-mouse can never lag or hang the mouse cursor. */
static CGEventRef passive_tap_cb(CGEventTapProxy proxy, CGEventType type,
                                 CGEventRef event, void *refcon) {
    (void)proxy;
    (void)refcon;
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (!g_reloading && g_passive_tap) {
            CGEventTapEnable(g_passive_tap, true);
        }
        return event;
    }
    if (type == kCGEventLeftMouseDown) {
        if (g_tiling_enabled && g_tiling_snap_areas) {
            tile_snap_on_mouse_down(CGEventGetLocation(event));
        }
    } else if (type == kCGEventLeftMouseDragged) {
        if (g_tiling_enabled && g_tiling_snap_areas) {
            tile_snap_on_mouse_drag(CGEventGetLocation(event), g_tiling_gap);
        }
    } else if (type == kCGEventLeftMouseUp) {
        if (g_tiling_enabled && g_tiling_snap_areas) {
            tile_action_t act = tile_snap_on_mouse_up(CGEventGetLocation(event), g_tiling_gap);
            if (act != TILE_NONE) {
                const tile_meta_t *m = tile_get_meta(act);
                log_info("snap", "%s", m ? m->name : "?");
            }
        }
    } else if (type == kCGEventMouseMoved) {
        if (bsp_is_active()) {
            bsp_on_mouse_moved(CGEventGetLocation(event));
        }
    }
    return event;
}

static CGEventMask g_passive_tap_mask = 0;
static CGEventMask g_scroll_tap_mask = 0;

static void detach_passive_tap(void) {
    if (g_passive_tap_src) {
        CFRunLoopRemoveSource(g_main_rl, g_passive_tap_src, kCFRunLoopCommonModes);
        CFRelease(g_passive_tap_src);
        g_passive_tap_src = NULL;
    }
    if (g_passive_tap) {
        CFRelease(g_passive_tap);
        g_passive_tap = NULL;
    }
    g_passive_tap_mask = 0;
}

static CGEventMask desired_passive_mask(void) {
    CGEventMask mask = 0;
    if (g_tiling_enabled && g_tiling_snap_areas) {
        mask |= CGEventMaskBit(kCGEventLeftMouseDown) |
                CGEventMaskBit(kCGEventLeftMouseDragged) |
                CGEventMaskBit(kCGEventLeftMouseUp);
    }
    if (bsp_needs_mouse_move()) {
        mask |= CGEventMaskBit(kCGEventMouseMoved);
    }
    return mask;
}

static void attach_passive_tap(void) {
    detach_passive_tap();
    CGEventMask mask = desired_passive_mask();
    g_passive_tap_mask = mask;
    if (mask == 0) return;
    g_passive_tap = CGEventTapCreate(
        kCGHIDEventTap, kCGHeadInsertEventTap, kCGEventTapOptionListenOnly,
        mask, passive_tap_cb, NULL);
    if (g_passive_tap) {
        g_passive_tap_src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, g_passive_tap, 0);
        CFRunLoopAddSource(g_main_rl, g_passive_tap_src, kCFRunLoopCommonModes);
        CGEventTapEnable(g_passive_tap, true);
    }
}

static CGEventMask desired_scroll_mask(void) {
    CGEventMask mask = CGEventMaskBit(kCGEventKeyDown);
    if (g_thumbwheel_volume || g_invert_mouse_scroll) {
        mask |= CGEventMaskBit(kCGEventScrollWheel);
    }
    if (g_trackpad_enabled && g_trackpad_count > 0) {
        mask |= CGEventMaskBit(kCGEventLeftMouseDown);
    }
    return mask;
}

static bool attach_event_taps(void) {
    if (g_tap_src) {
        CFRunLoopRemoveSource(g_main_rl, g_tap_src, kCFRunLoopCommonModes);
        CFRelease(g_tap_src);
        g_tap_src = NULL;
    }
    if (g_scroll_tap) {
        CFRelease(g_scroll_tap);
        g_scroll_tap = NULL;
    }
    CGEventMask mask = desired_scroll_mask();
    g_scroll_tap = CGEventTapCreate(
        kCGHIDEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
        mask, scroll_tap_cb, NULL);
    if (!g_scroll_tap) return false;
    g_scroll_tap_mask = mask;
    g_tap_src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, g_scroll_tap, 0);
    CFRunLoopAddSource(g_main_rl, g_tap_src, kCFRunLoopCommonModes);
    CGEventTapEnable(g_scroll_tap, true);
    attach_passive_tap();
    return true;
}

static void handle_signal(int sig) {
    if (sig == SIGHUP) {
        g_sighup = 1;
        if (g_event_src && g_main_rl) {
            CFRunLoopSourceSignal(g_event_src);
            CFRunLoopWakeUp(g_main_rl);
        }
        return;
    }
    g_stop = 1;
    if (g_main_rl) CFRunLoopStop(g_main_rl);
}

static int daemon_reload(const char *cfg_path);

/* Runs on the endpoint's HID callback thread: only enqueues and wakes main run loop. */
static void on_hidpp_event(void *ctx, const uint8_t *report, size_t len) {
    if (!report || len == 0) return;
    if (len > HIDPP_LONG_LEN) len = HIDPP_LONG_LEN;

    pthread_mutex_lock(&g_evq_lock);
    size_t next = (g_evq_head + 1) % EVENT_QUEUE_CAP;
    if (next == g_evq_tail) {
        g_evq_tail = (g_evq_tail + 1) % EVENT_QUEUE_CAP;
    }
    g_evq[g_evq_head].ep = (hid_endpoint_t *)ctx;
    memcpy(g_evq[g_evq_head].data, report, len);
    g_evq[g_evq_head].len = len;
    g_evq_head = next;
    pthread_mutex_unlock(&g_evq_lock);

    if (g_event_src && g_main_rl) {
        CFRunLoopSourceSignal(g_event_src);
        CFRunLoopWakeUp(g_main_rl);
    }
}

/* Runs on the main thread: drains queued HID++ notifications safely. */
static void drain_event_queue(void *info) {
    (void)info;
    if (g_sighup) {
        g_sighup = 0;
        log_info("daemon", "Received SIGHUP; reloading config");
        daemon_reload(g_config_path);
        return;
    }
    for (;;) {
        queued_event_t ev;
        pthread_mutex_lock(&g_evq_lock);
        if (g_evq_tail == g_evq_head) {
            pthread_mutex_unlock(&g_evq_lock);
            break;
        }
        ev = g_evq[g_evq_tail];
        g_evq_tail = (g_evq_tail + 1) % EVENT_QUEUE_CAP;
        pthread_mutex_unlock(&g_evq_lock);

        for (size_t i = 0; i < g_reprog_count; i++) {
            if (g_reprog[i].ep == ev.ep) {
                reprog_on_report(&g_reprog[i], ev.data, ev.len);
            }
        }
    }
}

static bool apply_to_device(hid_endpoint_t *ep, uint8_t dev_idx,
                            const logid_config_t *cfg, bool arm_reprog) {
    uint8_t maj = 0, min = 0;
    if (!hidpp_ping(ep, dev_idx, &maj, &min)) return false;

    char name[128] = "(unknown)";
    uint8_t dev_type = 0xFF;
    hidpp_get_device_name(ep, dev_idx, name, sizeof(name), &dev_type);

    if (dev_type == 3) { /* Mouse (MX Master) */
        if (cfg->has_dpi) {
            bool ok = mx_master_set_dpi(ep, dev_idx, cfg->dpi);
            log_info("apply", "%s | DPI=%u (%s)", name, cfg->dpi, ok ? "ok" : "skip");
        }
        if (cfg->has_smartshift) {
            bool ok = mx_master_set_smartshift(ep, dev_idx, cfg->smartshift_mode,
                                               cfg->smartshift_threshold, cfg->smartshift_torque);
            log_info("apply", "%s | SmartShift mode=%u thresh=%u (%s)",
                     name, cfg->smartshift_mode, cfg->smartshift_threshold, ok ? "ok" : "skip");
        }
        if (cfg->has_hires_wheel) {
            bool ok = mx_master_set_hires_wheel(ep, dev_idx, cfg->hires, cfg->invert_scroll, false);
            if (ok) g_invert_mouse_scroll = false; /* handled in mouse hardware; trackpad untouched */
            log_info("apply", "%s | HiRes=%d invert=%d (%s)",
                     name, cfg->hires, cfg->invert_scroll, ok ? "ok" : "skip");
        }
        if (cfg->has_thumbwheel) {
            bool ok = mx_master_set_thumbwheel(ep, dev_idx, cfg->invert_thumbwheel, false);
            log_info("apply", "%s | Thumbwheel invert=%d (%s)",
                     name, cfg->invert_thumbwheel, ok ? "ok" : "skip");
        }
        if (arm_reprog && g_reprog_count < MAX_DEVICES) {
            if (reprog_setup(&g_reprog[g_reprog_count], ep, dev_idx, cfg)) {
                g_reprog_count++;
            }
        }
    } else if (dev_type == 0) { /* Keyboard (MX Keys) */
        if (cfg->has_fn_lock) {
            bool ok = mx_keys_set_fn_lock(ep, dev_idx, cfg->fn_lock);
            log_info("apply", "%s | FnLock=%d (%s)", name, cfg->fn_lock, ok ? "ok" : "skip");
        }
        if (cfg->has_backlight) {
            bool ok = mx_keys_set_backlight(ep, dev_idx, cfg->backlight_enabled, cfg->backlight_level);
            log_info("apply", "%s | Backlight=%d level=%u (%s)",
                     name, cfg->backlight_enabled, cfg->backlight_level, ok ? "ok" : "skip");
        }
        if (cfg->has_os_layout) {
            bool ok = mx_keys_set_os_layout(ep, dev_idx, cfg->os_layout);
            log_info("apply", "%s | OSLayout=%u (%s)", name, cfg->os_layout, ok ? "ok" : "skip");
        }
        if (cfg->has_disable_keys) {
            bool ok = mx_keys_set_disabled_keys(ep, dev_idx, cfg->disable_keys_mask);
            log_info("apply", "%s | DisableKeys=0x%02X (%s)",
                     name, cfg->disable_keys_mask, ok ? "ok" : "skip");
        }
        if (arm_reprog && cfg->key_remap_count > 0 && g_reprog_count < MAX_DEVICES) {
            if (reprog_setup(&g_reprog[g_reprog_count], ep, dev_idx, cfg)) {
                g_reprog_count++;
            }
        }
    }
    return true;
}

static void daemon_close_endpoints(bool restore_devices) {
    for (size_t i = 0; i < g_ep_count; i++) {
        hid_transport_set_event_callback(g_eps[i], NULL, NULL);
    }
    if (restore_devices) {
        for (size_t i = 0; i < g_reprog_count; i++) {
            reprog_teardown(&g_reprog[i]);
        }
    }
    for (size_t i = 0; i < g_ep_count; i++) {
        hid_transport_close(g_eps[i]);
        g_eps[i] = NULL;
    }
    g_ep_count = 0;
    g_reprog_count = 0;

    /* Discard any queued events referencing now-closed endpoints */
    pthread_mutex_lock(&g_evq_lock);
    g_evq_tail = g_evq_head;
    pthread_mutex_unlock(&g_evq_lock);
}

static int daemon_reload(const char *cfg_path) {
    /* Pause event tap during synchronous BLE/HID++ I/O so macOS never stalls
       mouse/keyboard input or times out the tap. */
    g_reloading = true;
    if (g_scroll_tap) CGEventTapEnable(g_scroll_tap, false);
    g_last_reload = time(NULL);
    daemon_close_endpoints(false);

    logid_config_t cfg;
    config_init(&cfg);
    if (!config_load(&cfg, cfg_path)) {
        fprintf(stderr, "warn: config file not found; running with defaults.\n");
    }
    g_thumbwheel_volume = cfg.thumbwheel_volume;
    g_thumbwheel_invert = cfg.invert_thumbwheel;
    g_invert_mouse_scroll = cfg.has_hires_wheel && cfg.invert_scroll;
    g_tiling_enabled = cfg.tiling_enabled;
    g_tiling_snap_areas = cfg.tiling_snap_areas;
    g_tiling_gap = cfg.tiling_gap;
    memcpy(g_tile_shortcuts, cfg.tile_shortcuts, sizeof(g_tile_shortcuts));
    memset(g_fkey_remaps, 0, sizeof(g_fkey_remaps));
    {
        static const char *fkey_names[12] = {
            "brightness_down", "brightness_up", "backlight_down", "backlight_up",
            "dictation", "emoji", "mic_mute", "prev_track",
            "play_pause", "next_track", "mute", "volume_down"
        };
        for (size_t i = 0; i < cfg.key_remap_count; i++) {
            const char *act = cfg.key_remaps[i].action;
            if (!act[0] || strcasecmp(act, "none") == 0) continue;
            for (int f = 0; f < 12; f++) {
                if (strcasecmp(cfg.key_remaps[i].key_name, fkey_names[f]) == 0) {
                    snprintf(g_fkey_remaps[f], sizeof(g_fkey_remaps[f]), "%s", act);
                    log_info("fkey", "Map F%d -> %s", f + 1, act);
                    break;
                }
            }
        }
    }
    g_trackpad_enabled = cfg.trackpad_enabled;
    if (g_trackpad_enabled) {
        g_trackpad_count = trackpad_start(cfg.trackpad_gestures, on_trackpad_gesture, NULL);
    } else {
        trackpad_stop();
        g_trackpad_count = 0;
    }
    bsp_start(&cfg.bsp, g_main_rl);
    g_radial_enabled = cfg.radial_enabled;
    g_radial_shortcut = cfg.radial_shortcut;
    inject_set_radial_callback(g_radial_enabled ? launch_radial_menu : NULL);
    menubar_set_callback(on_menubar_action);
    menubar_set_enabled(cfg.menubar_enabled);

    g_last_battery = -1;
    int applied = 0;
    g_ep_count = hid_transport_open_all(g_eps, MAX_ENDPOINTS);
    for (size_t i = 0; i < g_ep_count; i++) {
        const hid_endpoint_info_t *info = hid_transport_info(g_eps[i]);
        if (info->kind == TRANSPORT_BOLT || info->kind == TRANSPORT_UNIFYING) {
            for (uint8_t slot = 1; slot <= 6; slot++) {
                if (apply_to_device(g_eps[i], slot, &cfg, true)) applied++;
                if (g_last_battery < 0) {
                    hidpp_battery_t b = hidpp_get_battery(g_eps[i], slot);
                    if (b.present) g_last_battery = b.level;
                }
            }
        } else {
            if (apply_to_device(g_eps[i], HIDPP_DEV_DIRECT, &cfg, true)) applied++;
            if (g_last_battery < 0) {
                hidpp_battery_t b = hidpp_get_battery(g_eps[i], HIDPP_DEV_DIRECT);
                if (b.present) g_last_battery = b.level;
            }
        }
        hid_transport_set_event_callback(g_eps[i], on_hidpp_event, g_eps[i]);
    }
    menubar_update(g_last_battery, bsp_is_active(), bsp_layout_name(bsp_get_layout()));
    g_last_reload = time(NULL);
    g_reloading = false;
    if (g_scroll_tap) {
        if (g_scroll_tap_mask != desired_scroll_mask()) {
            attach_event_taps();
        } else {
            CGEventTapEnable(g_scroll_tap, true);
            if (g_passive_tap_mask != desired_passive_mask()) {
                attach_passive_tap();
            }
        }
    }
    fflush(stdout);
    return applied;
}

static void apply_once(const char *cfg_path) {
    logid_config_t cfg;
    config_init(&cfg);
    if (!config_load(&cfg, cfg_path)) {
        fprintf(stderr, "warn: config file not found; nothing to apply.\n");
        return;
    }

    hid_endpoint_t *eps[MAX_ENDPOINTS];
    size_t n = hid_transport_open_all(eps, MAX_ENDPOINTS);
    for (size_t i = 0; i < n; i++) {
        const hid_endpoint_info_t *info = hid_transport_info(eps[i]);
        if (info->kind == TRANSPORT_BOLT || info->kind == TRANSPORT_UNIFYING) {
            for (uint8_t slot = 1; slot <= 6; slot++) apply_to_device(eps[i], slot, &cfg, false);
        } else {
            apply_to_device(eps[i], HIDPP_DEV_DIRECT, &cfg, false);
        }
        hid_transport_close(eps[i]);
    }
}

static void probe_device(hid_endpoint_t *ep, uint8_t dev_idx, bool show_features) {
    uint8_t maj = 0, min = 0;
    if (!hidpp_ping(ep, dev_idx, &maj, &min)) return;

    char name[128] = "(unknown)";
    uint8_t dev_type = 0xFF;
    hidpp_get_device_name(ep, dev_idx, name, sizeof(name), &dev_type);
    hidpp_battery_t bat = hidpp_get_battery(ep, dev_idx);

    const hid_endpoint_info_t *info = hid_transport_info(ep);
    printf("  [idx=0x%02X] %s (%s) | HID++ %u.%u | %s (PID 0x%04X)",
           dev_idx, name, hidpp_device_type_name(dev_type),
           maj, min, info->transport_name, info->product_id);
    if (bat.present) {
        printf(" | Battery: %u%%%s", bat.level, bat.charging ? " (charging)" : "");
    }
    printf("\n");

    if (dev_type == 3) {
        uint16_t dpi = 0;
        if (mx_master_get_dpi(ep, dev_idx, &dpi)) {
            printf("      DPI: %u\n", dpi);
        }
        smartshift_state_t ss = mx_master_get_smartshift(ep, dev_idx);
        if (ss.supported) {
            printf("      SmartShift: mode=%s threshold=%u%s\n",
                   ss.wheel_mode == 1 ? "freespin" : "ratchet",
                   ss.auto_disengage,
                   ss.enhanced ? " (enhanced)" : "");
        }
        hires_wheel_state_t hw = mx_master_get_hires_wheel(ep, dev_idx);
        if (hw.supported) {
            printf("      HiResWheel: hires=%s invert=%s divert=%s\n",
                   hw.hires ? "on" : "off",
                   hw.invert ? "on" : "off",
                   hw.divert ? "on" : "off");
        }
    }

    if (show_features) {
        hidpp_feature_t feats[MAX_FEATURES];
        size_t n = hidpp_enumerate_features(ep, dev_idx, feats, MAX_FEATURES);
        for (size_t i = 0; i < n; i++) {
            printf("      [%02u] 0x%04X v%u  %s\n",
                   feats[i].index, feats[i].id, feats[i].version,
                   hidpp_feature_name(feats[i].id));
        }
    }
}

static int            g_reload_retries = 0;
static CFAbsoluteTime g_reload_fire_at = 0.0;

static void schedule_reload(double delay_sec);

static void reload_timer_cb(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    (void)info;
    if (g_reload_timer) {
        CFRelease(g_reload_timer);
        g_reload_timer = NULL;
    }
    g_reload_fire_at = 0.0;
    int applied = daemon_reload(g_config_path);
    if (applied == 0 && g_reload_retries < 5) {
        g_reload_retries++;
        double delay = g_reload_retries <= 2 ? (2.0 * (double)(1 << (g_reload_retries - 1))) : 8.0;
        log_info("daemon", "No HID++ devices responded; retrying reload in %.1fs (%d/5)",
                 delay, g_reload_retries);
        schedule_reload(delay);
    } else {
        g_reload_retries = 0;
    }
}

static void schedule_reload(double delay_sec) {
    if (!g_main_rl) return;
    CFAbsoluteTime fire_at = CFAbsoluteTimeGetCurrent() + delay_sec;
    /* Never shorten an already-pending longer timer (e.g. hotplug 1.5s vs wake/backoff). */
    if (g_reload_timer && g_reload_fire_at >= fire_at) return;
    if (g_reload_timer) {
        CFRunLoopTimerInvalidate(g_reload_timer);
        CFRelease(g_reload_timer);
        g_reload_timer = NULL;
    }
    g_reload_fire_at = fire_at;
    g_reload_timer = CFRunLoopTimerCreate(kCFAllocatorDefault, fire_at, 0.0, 0, 0,
                                          reload_timer_cb, NULL);
    if (g_reload_timer) {
        CFRunLoopAddTimer(g_main_rl, g_reload_timer, kCFRunLoopCommonModes);
    }
}

static void power_cb(void *refcon, io_service_t service, uint32_t msg_type, void *msg_arg) {
    (void)refcon;
    (void)service;
    switch (msg_type) {
        case kIOMessageCanSystemSleep:
        case kIOMessageSystemWillSleep:
            IOAllowPowerChange(g_pwr_root, (long)msg_arg);
            break;
        case kIOMessageSystemHasPoweredOn:
            g_reload_retries = 0;
            log_info("daemon", "System woke from sleep; scheduling reload in 1.5s");
            schedule_reload(1.5);
            break;
        default:
            break;
    }
}

static void hotplug_cb(void *ctx, IOReturn res, void *sender, IOHIDDeviceRef dev) {
    (void)ctx;
    (void)res;
    (void)sender;
    (void)dev;
    /* IOHIDManager fires matching callbacks immediately on startup for already-attached devices;
     * debounce reloads within 3 seconds of the last reload. */
    if (time(NULL) - g_last_reload < 3) return;
    g_reload_retries = 0;
    log_info("daemon", "Logitech device connected; scheduling reload in 1.5s");
    schedule_reload(1.5);
}

static void perm_retry_timer_cb(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    (void)info;
    if (g_scroll_tap) return;
    if (!AXIsProcessTrusted()) return;
    if (!attach_event_taps()) return;

    log_info("daemon", "Accessibility granted — event tap attached live");

    if (g_perm_timer) {
        CFRunLoopTimerInvalidate(g_perm_timer);
        CFRelease(g_perm_timer);
        g_perm_timer = NULL;
    }
}

static int run_daemon(const char *cfg_path) {
    int lock_fd = open(DAEMON_PID_FILE, O_CREAT | O_RDWR, 0644);
    if (lock_fd >= 0) {
        if (flock(lock_fd, LOCK_EX | LOCK_NB) != 0) {
            log_error("daemon", "Another logid-c daemon is already running (%s)", DAEMON_PID_FILE);
            close(lock_fd);
            return 1;
        }
        if (ftruncate(lock_fd, 0) == 0) {
            char pid_buf[32];
            int n = snprintf(pid_buf, sizeof(pid_buf), "%d\n", (int)getpid());
            if (n > 0) (void)write(lock_fd, pid_buf, (size_t)n);
        }
    }

    g_config_path = cfg_path;
    signal(SIGINT, handle_signal);
    signal(SIGTERM, handle_signal);
    signal(SIGHUP, handle_signal);

    g_main_rl = CFRunLoopGetCurrent();

    CFRunLoopSourceContext ev_src_ctx;
    memset(&ev_src_ctx, 0, sizeof(ev_src_ctx));
    ev_src_ctx.perform = drain_event_queue;
    g_event_src = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &ev_src_ctx);
    if (g_event_src) {
        CFRunLoopAddSource(g_main_rl, g_event_src, kCFRunLoopCommonModes);
    }

    log_info("daemon", "Starting logid-c (config: %s)", cfg_path ? cfg_path : "~/.config/logid-c/config.ini");
    if (daemon_reload(cfg_path) == 0) {
        g_reload_retries = 1;
        log_info("daemon", "No HID++ devices responded at startup; retrying reload in 2.0s (1/5)");
        schedule_reload(2.0);
    }

    IONotificationPortRef pwr_port = NULL;
    io_object_t pwr_notifier = IO_OBJECT_NULL;
    g_pwr_root = IORegisterForSystemPower(NULL, &pwr_port, power_cb, &pwr_notifier);
    if (g_pwr_root != IO_OBJECT_NULL) {
        CFRunLoopAddSource(g_main_rl, IONotificationPortGetRunLoopSource(pwr_port),
                           kCFRunLoopDefaultMode);
    }

    IOHIDManagerRef mgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    if (mgr) {
        int32_t vid = LOGI_VID;
        CFNumberRef vid_num = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &vid);
        CFStringRef key = CFSTR(kIOHIDVendorIDKey);
        CFDictionaryRef match = CFDictionaryCreate(
            kCFAllocatorDefault, (const void **)&key, (const void **)&vid_num, 1,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFRelease(vid_num);
        IOHIDManagerSetDeviceMatching(mgr, match);
        CFRelease(match);
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, hotplug_cb, NULL);
        IOHIDManagerScheduleWithRunLoop(mgr, g_main_rl, kCFRunLoopDefaultMode);
        IOHIDManagerOpen(mgr, kIOHIDOptionsTypeNone);
    }

    /* Active tap for scroll/hotkeys/trackpad-click + listen-only tap for snap/FFM */
    if (!attach_event_taps()) {
        log_warn("daemon", "CGEventTapCreate failed (grant Accessibility permission); will auto-attach when granted");
        g_perm_timer = CFRunLoopTimerCreate(
            kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + 2.0, 2.0,
            0, 0, perm_retry_timer_cb, NULL);
        if (g_perm_timer) {
            CFRunLoopAddTimer(g_main_rl, g_perm_timer, kCFRunLoopCommonModes);
        }
    }

    log_info("daemon", "Ready | hid=%zu trackpad=%d tiling=%s bsp=%s (Ctrl+C to stop)",
             g_ep_count, g_trackpad_count, (g_tiling_enabled && g_scroll_tap) ? "on" : "off",
             bsp_is_active() ? "on" : "off");

    CFRunLoopRun();

    menubar_destroy();
    bsp_stop();
    trackpad_stop();

    if (g_perm_timer) {
        CFRunLoopTimerInvalidate(g_perm_timer);
        CFRelease(g_perm_timer);
        g_perm_timer = NULL;
    }
    if (g_reload_timer) {
        CFRunLoopTimerInvalidate(g_reload_timer);
        CFRelease(g_reload_timer);
        g_reload_timer = NULL;
    }
    detach_passive_tap();
    if (g_tap_src) {
        CFRunLoopRemoveSource(g_main_rl, g_tap_src, kCFRunLoopCommonModes);
        CFRelease(g_tap_src);
        g_tap_src = NULL;
    }
    if (g_scroll_tap) {
        CFRelease(g_scroll_tap);
        g_scroll_tap = NULL;
    }

    daemon_close_endpoints(true);

    if (g_event_src) {
        CFRunLoopRemoveSource(g_main_rl, g_event_src, kCFRunLoopCommonModes);
        CFRelease(g_event_src);
        g_event_src = NULL;
    }
    if (mgr) {
        IOHIDManagerUnscheduleFromRunLoop(mgr, g_main_rl, kCFRunLoopDefaultMode);
        IOHIDManagerClose(mgr, kIOHIDOptionsTypeNone);
        CFRelease(mgr);
    }
    if (g_pwr_root != IO_OBJECT_NULL) {
        IODeregisterForSystemPower(&pwr_notifier);
        IOServiceClose(g_pwr_root);
        IONotificationPortDestroy(pwr_port);
    }
    if (lock_fd >= 0) {
        unlink(DAEMON_PID_FILE);
        flock(lock_fd, LOCK_UN);
        close(lock_fd);
    }
    log_info("daemon", "Stopped");
    return 0;
}

int main(int argc, char **argv) {
    bool show_features = false;
    bool do_apply = false;
    bool do_daemon = false;
    bool do_ui = false;
    bool do_request_perms = false;
    const char *tile_cmd = NULL;
    const char *bsp_cmd = NULL;
    const char *action_cmd = NULL;
    const char *cfg_path = NULL;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--features") == 0 || strcmp(argv[i], "-f") == 0) {
            show_features = true;
        } else if (strcmp(argv[i], "--apply") == 0) {
            do_apply = true;
        } else if (strcmp(argv[i], "--daemon") == 0) {
            do_daemon = true;
        } else if (strcmp(argv[i], "--ui") == 0 || strcmp(argv[i], "--tui") == 0) {
            do_ui = true;
        } else if (strcmp(argv[i], "--request-permissions") == 0) {
            do_request_perms = true;
        } else if (strcmp(argv[i], "--tile") == 0 && i + 1 < argc) {
            tile_cmd = argv[++i];
        } else if (strcmp(argv[i], "--bsp") == 0 && i + 1 < argc) {
            bsp_cmd = argv[++i];
        } else if (strcmp(argv[i], "--action") == 0 && i + 1 < argc) {
            action_cmd = argv[++i];
        } else if ((strcmp(argv[i], "-c") == 0 || strcmp(argv[i], "--config") == 0) && i + 1 < argc) {
            cfg_path = argv[++i];
        } else if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
            printf("Usage: %s [--list] [--features] [--ui] [--apply] [--daemon] [--request-permissions] [--tile <action>] [--bsp <action>] [--action <name>] [-c config.ini]\n", argv[0]);
            return 0;
        }
    }

    if (do_request_perms) {
        const void *keys[] = { kAXTrustedCheckOptionPrompt };
        const void *vals[] = { kCFBooleanTrue };
        CFDictionaryRef opts = CFDictionaryCreate(
            kCFAllocatorDefault, keys, vals, 1,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        bool ax_ok = AXIsProcessTrustedWithOptions(opts);
        if (opts) CFRelease(opts);
        bool hid_ok = CGPreflightListenEventAccess();
        if (!hid_ok) hid_ok = CGRequestListenEventAccess();
        printf("accessibility=%s input_monitoring=%s\n",
               ax_ok ? "granted" : "prompted",
               hid_ok ? "granted" : "prompted");
        return 0;
    }

    if (action_cmd) {
        action_kind_t act = action_parse(action_cmd);
        if (act == ACTION_NONE) {
            fprintf(stderr, "error: unknown action '%s'\n", action_cmd);
            return 1;
        }
        inject_action(act);
        return 0;
    }

    if (bsp_cmd) {
        bsp_action_t act = bsp_parse_action(bsp_cmd);
        if (act == BSP_ACT_NONE) {
            fprintf(stderr, "error: unknown bsp action '%s'\n", bsp_cmd);
            return 1;
        }
        logid_config_t cfg;
        config_init(&cfg);
        config_load(&cfg, cfg_path);
        return bsp_oneshot(&cfg.bsp, act) ? 0 : 1;
    }

    if (tile_cmd) {
        tile_action_t act = tile_parse_action(tile_cmd);
        if (act == TILE_NONE) {
            fprintf(stderr, "error: unknown tile action '%s'\n", tile_cmd);
            return 1;
        }
        logid_config_t cfg;
        config_init(&cfg);
        config_load(&cfg, cfg_path);
        return tile_execute(act, cfg.tiling_gap) ? 0 : 1;
    }
    if (do_ui) return tui_run(cfg_path);
    if (do_daemon) return run_daemon(cfg_path);
    if (do_apply) {
        apply_once(cfg_path);
        return 0;
    }

    hid_endpoint_t *eps[MAX_ENDPOINTS];
    size_t n = hid_transport_open_all(eps, MAX_ENDPOINTS);
    if (n == 0) {
        printf("No Logitech HID++ endpoints found.\n");
        return 1;
    }

    printf("Found %zu Logitech HID++ endpoint(s):\n", n);
    for (size_t i = 0; i < n; i++) {
        const hid_endpoint_info_t *info = hid_transport_info(eps[i]);
        printf("Endpoint %zu: %s | PID=0x%04X | UP=0x%04X U=0x%04X | Transport=%s\n",
               i, info->product_name, info->product_id,
               info->usage_page, info->usage, info->transport_name);

        if (info->kind == TRANSPORT_BOLT || info->kind == TRANSPORT_UNIFYING) {
            for (uint8_t slot = 1; slot <= 6; slot++) {
                probe_device(eps[i], slot, show_features);
            }
        } else {
            probe_device(eps[i], HIDPP_DEV_DIRECT, show_features);
        }
        hid_transport_close(eps[i]);
    }
    return 0;
}
