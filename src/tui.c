#include "tui.h"
#include "config.h"
#include "hid_transport.h"
#include "hidpp.h"
#include "inject.h"
#include "mx_keys.h"
#include "mx_master.h"

#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>

#define MAX_PROBE_EPS 8

/* ANSI helpers */
#define ESC_ALT_ON    "\x1b[?1049h"
#define ESC_ALT_OFF   "\x1b[?1049l"
#define ESC_HIDE_CUR  "\x1b[?25l"
#define ESC_SHOW_CUR  "\x1b[?25h"
#define ESC_CLEAR     "\x1b[2J\x1b[H"
#define ESC_CLR_EOL   "\x1b[K"
#define ESC_RESET     "\x1b[0m"
#define ESC_BOLD      "\x1b[1m"
#define ESC_DIM       "\x1b[2m"
#define ESC_CYAN      "\x1b[36m"
#define ESC_GREEN     "\x1b[32m"
#define ESC_YELLOW    "\x1b[33m"
#define ESC_RED       "\x1b[31m"
#define ESC_SEL_BG    "\x1b[44;97;1m"
#define ESC_HDR_BG    "\x1b[46;30;1m"
#define ESC_BAR_KEY   "\x1b[30;47;1m"
#define ESC_BAR_LBL   "\x1b[97;40m"

typedef struct {
    bool found;
    char name[128];
    char transport[32];
    hidpp_battery_t bat;
    bool has_dpi;
    uint16_t dpi;
    smartshift_state_t ss;
    hires_wheel_state_t hw;
} live_device_t;

typedef enum {
    ROW_SECTION = 0,
    ROW_DPI,
    ROW_SMARTSHIFT_MODE,
    ROW_SMARTSHIFT_THRESH,
    ROW_SMARTSHIFT_TORQUE,
    ROW_HIRES,
    ROW_INVERT_SCROLL,
    ROW_THUMBWHEEL_MODE,
    ROW_INVERT_THUMB,
    ROW_GEST_THRESH,
    ROW_GEST_CLICK,
    ROW_GEST_UP,
    ROW_GEST_DOWN,
    ROW_GEST_LEFT,
    ROW_GEST_RIGHT,
    ROW_BTN_MODE_SHIFT,
    ROW_BTN_BACK,
    ROW_BTN_FORWARD,
    ROW_BTN_MIDDLE,
    ROW_FN_LOCK,
    ROW_BACKLIGHT,
    ROW_BACKLIGHT_LVL,
    ROW_OS_LAYOUT,
    ROW_DISABLE_KEYS,
} row_id_t;

typedef struct {
    row_id_t id;
    const char *label;
    const char *hint;
} ui_row_t;

static const ui_row_t k_rows[] = {
    { ROW_SECTION,           "MX MASTER",            "Mouse hardware & scroll" },
    { ROW_DPI,               "DPI",                  "Sensor sensitivity (step 100)" },
    { ROW_SMARTSHIFT_MODE,   "SmartShift Mode",      "ratchet | freespin" },
    { ROW_SMARTSHIFT_THRESH, "SmartShift Threshold", "1..254 (255 = off)" },
    { ROW_SMARTSHIFT_TORQUE, "SmartShift Torque",    "0..100 (MX Master 3S)" },
    { ROW_HIRES,             "Hi-Res Wheel",         "Keep off on MX Master 2S" },
    { ROW_INVERT_SCROLL,     "Invert Mouse Scroll",  "Hardware invert; trackpad untouched" },
    { ROW_THUMBWHEEL_MODE,   "Thumb Wheel Mode",     "volume | horizontal" },
    { ROW_INVERT_THUMB,      "Invert Thumb Wheel",   "Flip thumb wheel direction" },

    { ROW_SECTION,           "GESTURES (Thumb Button 0x00C3)", "Click or hold + swipe" },
    { ROW_GEST_THRESH,       "Swipe Threshold",      "Pixels before swipe triggers" },
    { ROW_GEST_CLICK,        "Gesture Click",        "Short click action" },
    { ROW_GEST_UP,           "Swipe Up",             "Hold + move up" },
    { ROW_GEST_DOWN,         "Swipe Down",           "Hold + move down" },
    { ROW_GEST_LEFT,         "Swipe Left",           "Hold + move left" },
    { ROW_GEST_RIGHT,        "Swipe Right",          "Hold + move right" },

    { ROW_SECTION,           "BUTTONS (ReprogControlsV4)", "Diverted mouse buttons" },
    { ROW_BTN_MODE_SHIFT,    "Mode Shift (0x00C4)",  "Top button behind wheel" },
    { ROW_BTN_BACK,          "Back (0x0053)",        "Side back button" },
    { ROW_BTN_FORWARD,       "Forward (0x0056)",     "Side forward button" },
    { ROW_BTN_MIDDLE,        "Middle (0x0052)",      "Wheel click" },

    { ROW_SECTION,           "MX KEYS",              "Keyboard hardware" },
    { ROW_FN_LOCK,           "Fn-Lock",              "true = F1-F12, false = media" },
    { ROW_BACKLIGHT,         "Backlight",            "Enable keyboard backlight" },
    { ROW_BACKLIGHT_LVL,     "Backlight Level",      "0..7 brightness" },
    { ROW_OS_LAYOUT,         "OS Layout",            "0 = macOS, 1 = Win/Linux" },
    { ROW_DISABLE_KEYS,      "Disable Keys Mask",    "bitmask (0x00..0x1F)" },
};

static const size_t k_row_count = sizeof(k_rows) / sizeof(k_rows[0]);

static struct termios g_orig_term;
static bool g_term_raw = false;
static volatile sig_atomic_t g_resized = 0;
static volatile sig_atomic_t g_quit = 0;

static void term_restore(void) {
    if (g_term_raw) {
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &g_orig_term);
        g_term_raw = false;
    }
    fputs(ESC_RESET ESC_SHOW_CUR ESC_ALT_OFF, stdout);
    fflush(stdout);
}

static bool term_enter_raw(void) {
    if (!isatty(STDIN_FILENO) || !isatty(STDOUT_FILENO)) return false;
    if (tcgetattr(STDIN_FILENO, &g_orig_term) != 0) return false;
    struct termios raw = g_orig_term;
    raw.c_lflag &= (tcflag_t)~(ECHO | ICANON);
    raw.c_cc[VMIN] = 1;
    raw.c_cc[VTIME] = 0;
    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) != 0) return false;
    g_term_raw = true;
    fputs(ESC_ALT_ON ESC_HIDE_CUR, stdout);
    fflush(stdout);
    return true;
}

static void on_winch(int sig) {
    (void)sig;
    g_resized = 1;
}

static void on_sigint(int sig) {
    (void)sig;
    g_quit = 1;
}

static void probe_live(live_device_t *dev) {
    memset(dev, 0, sizeof(*dev));
    hid_endpoint_t *eps[MAX_PROBE_EPS];
    size_t n = hid_transport_open_all(eps, MAX_PROBE_EPS);
    for (size_t i = 0; i < n && !dev->found; i++) {
        const hid_endpoint_info_t *info = hid_transport_info(eps[i]);
        uint8_t start = (info->kind == TRANSPORT_DIRECT) ? HIDPP_DEV_DIRECT : 1;
        uint8_t end   = (info->kind == TRANSPORT_DIRECT) ? HIDPP_DEV_DIRECT : 6;
        for (uint8_t idx = start; ; idx++) {
            uint8_t maj = 0, min = 0;
            if (hidpp_ping(eps[i], idx, &maj, &min)) {
                uint8_t dtype = 0xFF;
                hidpp_get_device_name(eps[i], idx, dev->name, sizeof(dev->name), &dtype);
                snprintf(dev->transport, sizeof(dev->transport), "%s", info->transport_name);
                dev->bat = hidpp_get_battery(eps[i], idx);
                if (dtype == 3) {
                    dev->has_dpi = mx_master_get_dpi(eps[i], idx, &dev->dpi);
                    dev->ss = mx_master_get_smartshift(eps[i], idx);
                    dev->hw = mx_master_get_hires_wheel(eps[i], idx);
                }
                dev->found = true;
                break;
            }
            if (idx == end) break;
        }
    }
    for (size_t i = 0; i < n; i++) hid_transport_close(eps[i]);
}

static int apply_config_live(const logid_config_t *cfg) {
    int applied = 0;
    hid_endpoint_t *eps[MAX_PROBE_EPS];
    size_t n = hid_transport_open_all(eps, MAX_PROBE_EPS);
    for (size_t i = 0; i < n; i++) {
        const hid_endpoint_info_t *info = hid_transport_info(eps[i]);
        uint8_t start = (info->kind == TRANSPORT_DIRECT) ? HIDPP_DEV_DIRECT : 1;
        uint8_t end   = (info->kind == TRANSPORT_DIRECT) ? HIDPP_DEV_DIRECT : 6;
        for (uint8_t idx = start; ; idx++) {
            uint8_t maj = 0, min = 0;
            if (hidpp_ping(eps[i], idx, &maj, &min)) {
                char name[128] = "";
                uint8_t dtype = 0xFF;
                hidpp_get_device_name(eps[i], idx, name, sizeof(name), &dtype);
                if (dtype == 3) {
                    if (cfg->has_dpi) mx_master_set_dpi(eps[i], idx, cfg->dpi);
                    if (cfg->has_smartshift) {
                        mx_master_set_smartshift(eps[i], idx, cfg->smartshift_mode,
                                                 cfg->smartshift_threshold, cfg->smartshift_torque);
                    }
                    if (cfg->has_hires_wheel) {
                        mx_master_set_hires_wheel(eps[i], idx, cfg->hires, cfg->invert_scroll, false);
                    }
                    if (cfg->has_thumbwheel) {
                        mx_master_set_thumbwheel(eps[i], idx, cfg->invert_thumbwheel, false);
                    }
                    applied++;
                } else if (dtype == 0) {
                    if (cfg->has_fn_lock) mx_keys_set_fn_lock(eps[i], idx, cfg->fn_lock);
                    if (cfg->has_backlight) {
                        mx_keys_set_backlight(eps[i], idx, cfg->backlight_enabled, cfg->backlight_level);
                    }
                    if (cfg->has_os_layout) mx_keys_set_os_layout(eps[i], idx, cfg->os_layout);
                    if (cfg->has_disable_keys) mx_keys_set_disabled_keys(eps[i], idx, cfg->disable_keys_mask);
                    applied++;
                }
            }
            if (idx == end) break;
        }
        hid_transport_close(eps[i]);
    }
    return applied;
}

static void format_value(const logid_config_t *cfg, row_id_t id, char *buf, size_t cap) {
    switch (id) {
        case ROW_DPI:               snprintf(buf, cap, "%u", cfg->has_dpi ? cfg->dpi : 1600); break;
        case ROW_SMARTSHIFT_MODE:   snprintf(buf, cap, "%s", cfg->smartshift_mode == 1 ? "freespin" : "ratchet"); break;
        case ROW_SMARTSHIFT_THRESH: snprintf(buf, cap, "%u%s", cfg->smartshift_threshold, cfg->smartshift_threshold == 255 ? " (off)" : ""); break;
        case ROW_SMARTSHIFT_TORQUE: snprintf(buf, cap, "%u%%", cfg->smartshift_torque); break;
        case ROW_HIRES:             snprintf(buf, cap, "%s", cfg->hires ? "true" : "false"); break;
        case ROW_INVERT_SCROLL:     snprintf(buf, cap, "%s", cfg->invert_scroll ? "true" : "false"); break;
        case ROW_THUMBWHEEL_MODE:   snprintf(buf, cap, "%s", cfg->thumbwheel_volume ? "volume" : "horizontal"); break;
        case ROW_INVERT_THUMB:      snprintf(buf, cap, "%s", cfg->invert_thumbwheel ? "true" : "false"); break;
        case ROW_GEST_THRESH:       snprintf(buf, cap, "%d", cfg->gesture_threshold > 0 ? cfg->gesture_threshold : 50); break;
        case ROW_GEST_CLICK:        snprintf(buf, cap, "%s", action_name(cfg->gesture_click)); break;
        case ROW_GEST_UP:           snprintf(buf, cap, "%s", action_name(cfg->gesture_up)); break;
        case ROW_GEST_DOWN:         snprintf(buf, cap, "%s", action_name(cfg->gesture_down)); break;
        case ROW_GEST_LEFT:         snprintf(buf, cap, "%s", action_name(cfg->gesture_left)); break;
        case ROW_GEST_RIGHT:        snprintf(buf, cap, "%s", action_name(cfg->gesture_right)); break;
        case ROW_BTN_MODE_SHIFT:    snprintf(buf, cap, "%s", action_name(cfg->btn_mode_shift)); break;
        case ROW_BTN_BACK:          snprintf(buf, cap, "%s", action_name(cfg->btn_back)); break;
        case ROW_BTN_FORWARD:       snprintf(buf, cap, "%s", action_name(cfg->btn_forward)); break;
        case ROW_BTN_MIDDLE:        snprintf(buf, cap, "%s", action_name(cfg->btn_middle)); break;
        case ROW_FN_LOCK:           snprintf(buf, cap, "%s", cfg->fn_lock ? "true" : "false"); break;
        case ROW_BACKLIGHT:         snprintf(buf, cap, "%s", cfg->backlight_enabled ? "true" : "false"); break;
        case ROW_BACKLIGHT_LVL:     snprintf(buf, cap, "%u / 7", cfg->backlight_level); break;
        case ROW_OS_LAYOUT:         snprintf(buf, cap, "%u (%s)", cfg->os_layout, cfg->os_layout == 0 ? "macOS" : "Win/Linux"); break;
        case ROW_DISABLE_KEYS:      snprintf(buf, cap, "0x%02X", cfg->disable_keys_mask); break;
        default:                    buf[0] = '\0'; break;
    }
}

static action_kind_t cycle_action(action_kind_t cur, int delta) {
    int n = (int)ACTION_COUNT;
    int next = ((int)cur + delta + n) % n;
    return (action_kind_t)next;
}

static void modify_row(logid_config_t *cfg, row_id_t id, int delta) {
    switch (id) {
        case ROW_DPI: {
            int v = (cfg->has_dpi ? (int)cfg->dpi : 1600) + delta * 100;
            if (v < 200) v = 200;
            if (v > 8000) v = 8000;
            cfg->has_dpi = true;
            cfg->dpi = (uint16_t)v;
            break;
        }
        case ROW_SMARTSHIFT_MODE:
            cfg->has_smartshift = true;
            cfg->smartshift_mode = (cfg->smartshift_mode == 1) ? 2 : 1;
            break;
        case ROW_SMARTSHIFT_THRESH: {
            int v = (int)cfg->smartshift_threshold + delta * 5;
            if (v < 1) v = 1;
            if (v > 255) v = 255;
            cfg->has_smartshift = true;
            cfg->smartshift_threshold = (uint8_t)v;
            break;
        }
        case ROW_SMARTSHIFT_TORQUE: {
            int v = (int)cfg->smartshift_torque + delta * 5;
            if (v < 0) v = 0;
            if (v > 100) v = 100;
            cfg->has_smartshift = true;
            cfg->smartshift_torque = (uint8_t)v;
            break;
        }
        case ROW_HIRES:
            cfg->has_hires_wheel = true;
            cfg->hires = !cfg->hires;
            break;
        case ROW_INVERT_SCROLL:
            cfg->has_hires_wheel = true;
            cfg->invert_scroll = !cfg->invert_scroll;
            break;
        case ROW_THUMBWHEEL_MODE:
            cfg->has_thumbwheel = true;
            cfg->thumbwheel_volume = !cfg->thumbwheel_volume;
            break;
        case ROW_INVERT_THUMB:
            cfg->has_thumbwheel = true;
            cfg->invert_thumbwheel = !cfg->invert_thumbwheel;
            break;
        case ROW_GEST_THRESH: {
            int v = (cfg->gesture_threshold > 0 ? cfg->gesture_threshold : 50) + delta * 10;
            if (v < 10) v = 10;
            if (v > 500) v = 500;
            cfg->gesture_threshold = v;
            break;
        }
        case ROW_GEST_CLICK:     cfg->gesture_click = cycle_action(cfg->gesture_click, delta); break;
        case ROW_GEST_UP:        cfg->gesture_up = cycle_action(cfg->gesture_up, delta); break;
        case ROW_GEST_DOWN:      cfg->gesture_down = cycle_action(cfg->gesture_down, delta); break;
        case ROW_GEST_LEFT:      cfg->gesture_left = cycle_action(cfg->gesture_left, delta); break;
        case ROW_GEST_RIGHT:     cfg->gesture_right = cycle_action(cfg->gesture_right, delta); break;
        case ROW_BTN_MODE_SHIFT: cfg->btn_mode_shift = cycle_action(cfg->btn_mode_shift, delta); break;
        case ROW_BTN_BACK:       cfg->btn_back = cycle_action(cfg->btn_back, delta); break;
        case ROW_BTN_FORWARD:    cfg->btn_forward = cycle_action(cfg->btn_forward, delta); break;
        case ROW_BTN_MIDDLE:     cfg->btn_middle = cycle_action(cfg->btn_middle, delta); break;
        case ROW_FN_LOCK:
            cfg->has_fn_lock = true;
            cfg->fn_lock = !cfg->fn_lock;
            break;
        case ROW_BACKLIGHT:
            cfg->has_backlight = true;
            cfg->backlight_enabled = !cfg->backlight_enabled;
            break;
        case ROW_BACKLIGHT_LVL: {
            int v = (int)cfg->backlight_level + delta;
            if (v < 0) v = 0;
            if (v > 7) v = 7;
            cfg->has_backlight = true;
            cfg->backlight_level = (uint8_t)v;
            break;
        }
        case ROW_OS_LAYOUT:
            cfg->has_os_layout = true;
            cfg->os_layout = (cfg->os_layout == 0) ? 1 : 0;
            break;
        case ROW_DISABLE_KEYS: {
            int v = ((int)cfg->disable_keys_mask + delta + 32) % 32;
            cfg->has_disable_keys = true;
            cfg->disable_keys_mask = (uint8_t)v;
            break;
        }
        default:
            break;
    }
}

static void render_battery_bar(uint8_t pct, bool charging) {
    int filled = (pct + 5) / 10;
    if (filled > 10) filled = 10;
    const char *color = (pct <= 15) ? ESC_RED : (pct <= 40 ? ESC_YELLOW : ESC_GREEN);
    printf("Bat %s[", color);
    for (int i = 0; i < 10; i++) fputs(i < filled ? "|" : ".", stdout);
    printf("] %u%%%s" ESC_RESET, pct, charging ? "+" : "");
}

static void render(const logid_config_t *cfg, const live_device_t *dev,
                   const char *resolved_path, size_t sel, size_t scroll,
                   bool dirty, const char *status_msg) {
    struct winsize ws = {.ws_row = 24, .ws_col = 80};
    ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws);
    int rows = ws.ws_row > 10 ? ws.ws_row : 24;
    int cols = ws.ws_col > 40 ? ws.ws_col : 80;

    fputs(ESC_CLEAR, stdout);

    /* Line 1: Top bar */
    printf(ESC_HDR_BG " logid-c Config UI " ESC_RESET "  " ESC_BOLD "%s%s" ESC_RESET ESC_CLR_EOL "\n",
           resolved_path, dirty ? " *" : "");

    /* Line 2: Live hardware status */
    if (dev->found) {
        printf(" " ESC_CYAN "%s" ESC_RESET " (%s)  ", dev->name, dev->transport);
        if (dev->bat.present) {
            render_battery_bar(dev->bat.level, dev->bat.charging);
            fputs("  ", stdout);
        }
        if (dev->has_dpi) printf("DPI:" ESC_BOLD "%u" ESC_RESET "  ", dev->dpi);
        if (dev->ss.supported) {
            printf("Wheel:" ESC_BOLD "%s" ESC_RESET "  ",
                   dev->ss.wheel_mode == 1 ? "freespin" : "ratchet");
        }
        fputs(ESC_CLR_EOL "\n", stdout);
    } else {
        printf(" " ESC_YELLOW "No Logitech HID++ device detected" ESC_RESET ESC_CLR_EOL "\n");
    }

    /* Line 3: Column header */
    printf(ESC_DIM " %-26s %-22s %s" ESC_RESET ESC_CLR_EOL "\n", "SETTING", "VALUE", "INFO");

    /* Body rows: leave 3 lines for header + 2 lines for status/footer */
    int body_height = rows - 5;
    if (body_height < 1) body_height = 1;

    for (int r = 0; r < body_height; r++) {
        size_t idx = scroll + (size_t)r;
        if (idx >= k_row_count) {
            fputs(ESC_CLR_EOL "\n", stdout);
            continue;
        }
        const ui_row_t *row = &k_rows[idx];
        if (row->id == ROW_SECTION) {
            printf(ESC_CYAN ESC_BOLD " [%s]" ESC_RESET " " ESC_DIM "%s" ESC_RESET ESC_CLR_EOL "\n",
                   row->label, row->hint);
        } else {
            char val[64];
            format_value(cfg, row->id, val, sizeof(val));
            if (idx == sel) {
                printf(ESC_SEL_BG " > %-24s < %-18s >  %-*s" ESC_RESET ESC_CLR_EOL "\n",
                       row->label, val,
                       cols > 54 ? cols - 54 : 1,
                       row->hint);
            } else {
                printf("   %-24s   " ESC_GREEN "%-18s" ESC_RESET "   " ESC_DIM "%s" ESC_RESET ESC_CLR_EOL "\n",
                       row->label, val, row->hint);
            }
        }
    }

    /* Status line */
    printf(" " ESC_YELLOW "%s" ESC_RESET ESC_CLR_EOL "\n", status_msg ? status_msg : "");

    /* htop-style bottom hotkey bar */
    printf(ESC_BAR_KEY " ↑↓ " ESC_BAR_LBL "Move "
           ESC_BAR_KEY " ←→/Space " ESC_BAR_LBL "Change "
           ESC_BAR_KEY " s " ESC_BAR_LBL "Save "
           ESC_BAR_KEY " a " ESC_BAR_LBL "Save & Apply "
           ESC_BAR_KEY " r " ESC_BAR_LBL "Reload "
           ESC_BAR_KEY " q " ESC_BAR_LBL "Quit"
           ESC_RESET ESC_CLR_EOL);
    fflush(stdout);
}

static size_t next_selectable(size_t cur, int dir) {
    size_t idx = cur;
    for (size_t step = 0; step < k_row_count; step++) {
        if (dir > 0) {
            if (idx + 1 >= k_row_count) return cur;
            idx++;
        } else {
            if (idx == 0) return cur;
            idx--;
        }
        if (k_rows[idx].id != ROW_SECTION) return idx;
    }
    return cur;
}

int tui_run(const char *cfg_path) {
    char resolved[512];
    if (!config_resolve_path(cfg_path, resolved, sizeof(resolved))) {
        fprintf(stderr, "error: could not resolve config path.\n");
        return 1;
    }

    logid_config_t cfg;
    config_init(&cfg);
    bool loaded = config_load(&cfg, cfg_path);
    if (!loaded) {
        cfg.has_dpi = true;
        cfg.dpi = 1600;
        cfg.has_smartshift = true;
        cfg.has_hires_wheel = true;
        cfg.hires = false;
        cfg.invert_scroll = true;
        cfg.has_thumbwheel = true;
        cfg.thumbwheel_volume = true;
        cfg.gesture_threshold = 50;
    }

    live_device_t dev;
    probe_live(&dev);

    if (!term_enter_raw()) {
        fprintf(stderr, "error: --ui requires an interactive terminal (TTY).\n");
        return 1;
    }

    signal(SIGWINCH, on_winch);
    signal(SIGINT, on_sigint);
    signal(SIGTERM, on_sigint);

    size_t sel = next_selectable(0, 1);
    size_t scroll = 0;
    bool dirty = !loaded;
    char status[160];
    snprintf(status, sizeof(status), "%s",
             loaded ? "Loaded config. Press ←/→ or Space to edit." :
                      "New config (not saved yet). Press 's' to save.");

    while (!g_quit) {
        struct winsize ws = {.ws_row = 24, .ws_col = 80};
        ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws);
        int body_height = (ws.ws_row > 10 ? ws.ws_row : 24) - 5;
        if (body_height < 1) body_height = 1;

        if (sel < scroll) scroll = sel;
        if (sel >= scroll + (size_t)body_height) scroll = sel - (size_t)body_height + 1;
        if (scroll > 0 && k_rows[scroll - 1].id == ROW_SECTION && sel == scroll) {
            scroll--; /* keep section header visible above first item */
        }

        render(&cfg, &dev, resolved, sel, scroll, dirty, status);

        unsigned char ch = 0;
        ssize_t n = read(STDIN_FILENO, &ch, 1);
        if (n <= 0) {
            if (g_resized) { g_resized = 0; continue; }
            break;
        }

        if (ch == 'q' || ch == 'Q') {
            break;
        } else if (ch == 'j') {
            sel = next_selectable(sel, 1);
        } else if (ch == 'k') {
            sel = next_selectable(sel, -1);
        } else if (ch == 'h') {
            modify_row(&cfg, k_rows[sel].id, -1);
            dirty = true;
            status[0] = '\0';
        } else if (ch == 'l' || ch == ' ' || ch == '\r' || ch == '\n') {
            modify_row(&cfg, k_rows[sel].id, 1);
            dirty = true;
            status[0] = '\0';
        } else if (ch == 's' || ch == 'S') {
            if (config_save(&cfg, cfg_path)) {
                dirty = false;
                snprintf(status, sizeof(status), "Saved to %s", resolved);
            } else {
                snprintf(status, sizeof(status), "Error: failed to write %s", resolved);
            }
        } else if (ch == 'a' || ch == 'A') {
            bool saved = config_save(&cfg, cfg_path);
            int count = apply_config_live(&cfg);
            probe_live(&dev);
            if (saved) dirty = false;
            snprintf(status, sizeof(status), "%s; applied live to %d device(s).",
                     saved ? "Saved" : "Save failed", count);
        } else if (ch == 'r' || ch == 'R') {
            config_init(&cfg);
            loaded = config_load(&cfg, cfg_path);
            probe_live(&dev);
            dirty = false;
            snprintf(status, sizeof(status), "%s",
                     loaded ? "Reloaded config and refreshed live device state." :
                              "Config file not found; refreshed live device state.");
        } else if (ch == 0x1B) {
            /* Escape sequence (arrow keys) or standalone Esc */
            struct termios cur_t;
            tcgetattr(STDIN_FILENO, &cur_t);
            struct termios nb = cur_t;
            nb.c_cc[VMIN] = 0;
            nb.c_cc[VTIME] = 1; /* 100ms */
            tcsetattr(STDIN_FILENO, TCSANOW, &nb);

            unsigned char seq[2] = {0, 0};
            ssize_t r1 = read(STDIN_FILENO, &seq[0], 1);
            ssize_t r2 = (r1 == 1) ? read(STDIN_FILENO, &seq[1], 1) : 0;
            tcsetattr(STDIN_FILENO, TCSANOW, &cur_t);

            if (r1 == 0) {
                break; /* standalone Esc quits */
            } else if (r1 == 1 && r2 == 1 && seq[0] == '[') {
                if (seq[1] == 'A') sel = next_selectable(sel, -1);      /* Up */
                else if (seq[1] == 'B') sel = next_selectable(sel, 1);  /* Down */
                else if (seq[1] == 'C') { modify_row(&cfg, k_rows[sel].id, 1); dirty = true; status[0] = '\0'; }  /* Right */
                else if (seq[1] == 'D') { modify_row(&cfg, k_rows[sel].id, -1); dirty = true; status[0] = '\0'; } /* Left */
            }
        }
    }

    term_restore();
    return 0;
}
