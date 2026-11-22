#include "tui.h"
#include "config.h"
#include "hid_transport.h"
#include "hidpp.h"
#include "inject.h"
#include "mx_keys.h"
#include "mx_master.h"

#include <CoreFoundation/CoreFoundation.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define MAX_PROBE_EPS 8

/* ANSI terminal control */
#define ESC_ALT_ON    "\x1b[?1049h"
#define ESC_ALT_OFF   "\x1b[?1049l"
#define ESC_HIDE_CUR  "\x1b[?25l"
#define ESC_SHOW_CUR  "\x1b[?25h"
#define ESC_CLEAR     "\x1b[2J\x1b[H"
#define ESC_RESET     "\x1b[0m"
#define ESC_BOLD      "\x1b[1m"

/* btop-inspired TrueColor palettes (Dark = Catppuccin/btop default, Light = btop Light) */
typedef struct {
    const char *name;
    const char *bg;         /* main background + default text */
    const char *fg;         /* primary text */
    const char *dim;        /* muted / secondary text */
    const char *box_dev;    /* top device box border (cyan/teal) */
    const char *box_set;    /* settings box border (blue/lavender) */
    const char *box_insp;   /* inspector box border (purple/mauve) */
    const char *box_ctrl;   /* controls box border (green/mint) */
    const char *title;      /* bold box title */
    const char *hi;         /* superscript / hotkey highlight */
    const char *sel;        /* selected row */
    const char *tab_on;     /* active tab */
    const char *tab_off;    /* inactive tab */
    const char *val;        /* normal value */
    const char *ok;         /* green (ON / good battery / saved) */
    const char *mid;        /* yellow/amber (mid battery / unsaved) */
    const char *low;        /* red (low battery / error) */
    const char *off;        /* muted OFF badge */
    const char *meter_off;  /* empty meter cell */
} btop_theme_t;

static const btop_theme_t k_btop_dark = {
    .name      = "btop-dark",
    .bg        = "\x1b[0;48;2;17;17;27;38;2;205;214;244m",
    .fg        = "\x1b[0;48;2;17;17;27;38;2;205;214;244m",
    .dim       = "\x1b[0;48;2;17;17;27;38;2;127;132;156m",
    .box_dev   = "\x1b[0;48;2;17;17;27;38;2;116;199;236m",
    .box_set   = "\x1b[0;48;2;17;17;27;38;2;137;180;250m",
    .box_insp  = "\x1b[0;48;2;17;17;27;38;2;203;166;247m",
    .box_ctrl  = "\x1b[0;48;2;17;17;27;38;2;166;227;161m",
    .title     = "\x1b[0;1;48;2;17;17;27;38;2;235;240;255m",
    .hi        = "\x1b[0;1;48;2;17;17;27;38;2;249;226;175m",
    .sel       = "\x1b[0;1;48;2;49;50;68;38;2;137;220;235m",
    .tab_on    = "\x1b[0;1;48;2;137;180;250;38;2;17;17;27m",
    .tab_off   = "\x1b[0;48;2;17;17;27;38;2;147;153;178m",
    .val       = "\x1b[0;48;2;17;17;27;38;2;148;226;213m",
    .ok        = "\x1b[0;1;48;2;17;17;27;38;2;166;227;161m",
    .mid       = "\x1b[0;1;48;2;17;17;27;38;2;249;226;175m",
    .low       = "\x1b[0;1;48;2;17;17;27;38;2;243;139;168m",
    .off       = "\x1b[0;48;2;17;17;27;38;2;108;112;134m",
    .meter_off = "\x1b[0;48;2;17;17;27;38;2;69;71;90m",
};

static const btop_theme_t k_btop_light = {
    .name      = "btop-light",
    .bg        = "\x1b[0;48;2;239;241;245;38;2;76;79;105m",
    .fg        = "\x1b[0;48;2;239;241;245;38;2;76;79;105m",
    .dim       = "\x1b[0;48;2;239;241;245;38;2;124;127;147m",
    .box_dev   = "\x1b[0;48;2;239;241;245;38;2;23;146;153m",
    .box_set   = "\x1b[0;48;2;239;241;245;38;2;30;102;245m",
    .box_insp  = "\x1b[0;48;2;239;241;245;38;2;136;57;239m",
    .box_ctrl  = "\x1b[0;48;2;239;241;245;38;2;64;160;43m",
    .title     = "\x1b[0;1;48;2;239;241;245;38;2;44;46;64m",
    .hi        = "\x1b[0;1;48;2;239;241;245;38;2;223;142;29m",
    .sel       = "\x1b[0;1;48;2;204;208;218;38;2;30;102;245m",
    .tab_on    = "\x1b[0;1;48;2;30;102;245;38;2;239;241;245m",
    .tab_off   = "\x1b[0;48;2;239;241;245;38;2;108;111;133m",
    .val       = "\x1b[0;48;2;239;241;245;38;2;23;146;153m",
    .ok        = "\x1b[0;1;48;2;239;241;245;38;2;64;160;43m",
    .mid       = "\x1b[0;1;48;2;239;241;245;38;2;223;142;29m",
    .low       = "\x1b[0;1;48;2;239;241;245;38;2;210;15;57m",
    .off       = "\x1b[0;48;2;239;241;245;38;2;156;160;176m",
    .meter_off = "\x1b[0;48;2;239;241;245;38;2;188;192;204m",
};

typedef enum {
    TAB_MOUSE = 0,
    TAB_GESTURES,
    TAB_BUTTONS,
    TAB_KEYBOARD,
    TAB_TILING,
    TAB_TRACKPAD,
    TAB_BSP,
    TAB_COUNT,
} ui_tab_t;

static const char *k_tab_names[TAB_COUNT] = {
    "Mouse", "Gestures", "Buttons", "Keyboard", "Tiling", "Trackpad", "BSP",
};

typedef struct {
    bool found;
    char name[128];
    char transport[32];
    uint16_t pid;
    uint8_t ver_maj;
    uint8_t ver_min;
    hidpp_battery_t bat;
    bool has_dpi;
    uint16_t dpi;
    smartshift_state_t ss;
    hires_wheel_state_t hw;
} live_device_t;

typedef enum {
    ROW_DPI = 0,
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

    ROW_TILE_ENABLED,
    ROW_TILE_SNAP_AREAS,
    ROW_TILE_GAP,
    ROW_TILE_MAXIMIZE,
    ROW_TILE_MAX_HEIGHT,
    ROW_TILE_LEFT,
    ROW_TILE_RIGHT,
    ROW_TILE_TOP,
    ROW_TILE_BOTTOM,
    ROW_TILE_TOP_LEFT,
    ROW_TILE_TOP_RIGHT,
    ROW_TILE_BOTTOM_LEFT,
    ROW_TILE_BOTTOM_RIGHT,
    ROW_TILE_FIRST_THIRD,
    ROW_TILE_NEXT_DISP,
    ROW_TILE_PREV_DISP,
    ROW_TILE_LARGER,
    ROW_TILE_SMALLER,
    ROW_TILE_CENTER,
    ROW_TILE_RESTORE,

    ROW_TP_ENABLED,
    ROW_TP_CLICK_3,
    ROW_TP_TAP_3,
    ROW_TP_CLICK_4,
    ROW_TP_TAP_4,
    ROW_TP_SWIPE_3_UP,
    ROW_TP_SWIPE_3_DOWN,
    ROW_TP_SWIPE_3_LEFT,
    ROW_TP_SWIPE_3_RIGHT,
    ROW_TP_SWIPE_4_UP,
    ROW_TP_SWIPE_4_DOWN,
    ROW_TP_SWIPE_4_LEFT,
    ROW_TP_SWIPE_4_RIGHT,
    ROW_TP_SWIPE_2_EDGE,
    ROW_TP_REST1_LEFT,
    ROW_TP_REST1_RIGHT,

    ROW_BSP_ENABLED,
    ROW_BSP_LAYOUT,
    ROW_BSP_FFM,
    ROW_BSP_GAP,
    ROW_BSP_PAD_TOP,
    ROW_BSP_PAD_BOTTOM,
    ROW_BSP_PAD_LEFT,
    ROW_BSP_PAD_RIGHT,
    ROW_BSP_RATIO,
    ROW_DAEMON_MENUBAR,
} row_id_t;

typedef struct {
    ui_tab_t tab;
    row_id_t id;
    const char *label;
    const char *ini_key;
    const char *feature;
    const char *desc;
} ui_item_t;

static const ui_item_t k_items[] = {
    { TAB_MOUSE,    ROW_DPI,               "dpi",                  "[mx_master] dpi",                  "0x2201 AdjustableDPI",   "Sensor pointer sensitivity (200..8000, step 100)." },
    { TAB_MOUSE,    ROW_SMARTSHIFT_MODE,   "smartshift_mode",      "[mx_master] smartshift_mode",      "0x2110/2111 SmartShift", "Wheel mode: ratchet clicks or smooth free-spin." },
    { TAB_MOUSE,    ROW_SMARTSHIFT_THRESH, "smartshift_threshold", "[mx_master] smartshift_threshold", "0x2110/2111 SmartShift", "Speed threshold to auto-disengage ratchet (255=off)." },
    { TAB_MOUSE,    ROW_SMARTSHIFT_TORQUE, "smartshift_torque",    "[mx_master] smartshift_torque",    "0x2111 SmartShiftEnh",   "Ratchet torque resistance 0..100% (MX Master 3S)." },
    { TAB_MOUSE,    ROW_HIRES,             "hires",                "[mx_master] hires",                "0x2121 HiResWheel",      "Hi-Res multiplier. Keep OFF on MX Master 2S BLE." },
    { TAB_MOUSE,    ROW_INVERT_SCROLL,     "invert_scroll",        "[mx_master] invert_scroll",        "0x2121 HiResWheel",      "Reverses mouse scroll in hardware; trackpad untouched." },
    { TAB_MOUSE,    ROW_THUMBWHEEL_MODE,   "thumbwheel_mode",      "[mx_master] thumbwheel_mode",      "0x2150 / CGEventTap",    "Map horizontal thumb wheel to macOS volume up/down." },
    { TAB_MOUSE,    ROW_INVERT_THUMB,      "invert_thumbwheel",    "[mx_master] invert_thumbwheel",    "0x2150 / CGEventTap",    "Invert horizontal thumb wheel direction." },

    { TAB_GESTURES, ROW_GEST_THRESH,       "threshold",            "[gestures] threshold",             "0x1B04 RawXY",           "Accumulated pixel delta before swipe triggers." },
    { TAB_GESTURES, ROW_GEST_CLICK,        "click",                "[gestures] click",                 "0x1B04 CID 0x00C3",      "Action on short click of thumb gesture button." },
    { TAB_GESTURES, ROW_GEST_UP,           "up",                   "[gestures] up",                    "0x1B04 CID 0x00C3",      "Action on hold gesture button + swipe up." },
    { TAB_GESTURES, ROW_GEST_DOWN,         "down",                 "[gestures] down",                  "0x1B04 CID 0x00C3",      "Action on hold gesture button + swipe down." },
    { TAB_GESTURES, ROW_GEST_LEFT,         "left",                 "[gestures] left",                  "0x1B04 CID 0x00C3",      "Action on hold gesture button + swipe left." },
    { TAB_GESTURES, ROW_GEST_RIGHT,        "right",                "[gestures] right",                 "0x1B04 CID 0x00C3",      "Action on hold gesture button + swipe right." },

    { TAB_BUTTONS,  ROW_BTN_MODE_SHIFT,    "mode_shift",           "[buttons] mode_shift",             "0x1B04 CID 0x00C4",      "Top button behind main scroll wheel." },
    { TAB_BUTTONS,  ROW_BTN_BACK,          "back",                 "[buttons] back",                   "0x1B04 CID 0x0053",      "Side thumb Back button." },
    { TAB_BUTTONS,  ROW_BTN_FORWARD,       "forward",              "[buttons] forward",                "0x1B04 CID 0x0056",      "Side thumb Forward button." },
    { TAB_BUTTONS,  ROW_BTN_MIDDLE,        "middle",               "[buttons] middle",                 "0x1B04 CID 0x0052",      "Main scroll wheel middle click." },

    { TAB_KEYBOARD, ROW_FN_LOCK,           "fn_lock",              "[mx_keys] fn_lock",                "0x40A3 FnInversion",     "ON = standard F1-F12 keys, OFF = media keys." },
    { TAB_KEYBOARD, ROW_BACKLIGHT,         "backlight",            "[mx_keys] backlight",              "0x1982/1983 Backlight",  "Enable or disable MX Keys keyboard illumination." },
    { TAB_KEYBOARD, ROW_BACKLIGHT_LVL,     "backlight_level",      "[mx_keys] backlight_level",        "0x1982/1983 Backlight",  "Keyboard backlight brightness level (0..7)." },
    { TAB_KEYBOARD, ROW_OS_LAYOUT,         "os_layout",            "[mx_keys] os_layout",              "0x4531 MultiPlatform",   "Host OS layout index (0=macOS, 1=Win/Linux)." },
    { TAB_KEYBOARD, ROW_DISABLE_KEYS,      "disable_keys_mask",    "[mx_keys] disable_keys_mask",      "0x4521 DisableKeys",     "Bitmask: 0x01 Caps, 0x02 Num, 0x04 Scr, 0x08 Ins." },

    { TAB_TILING,   ROW_TILE_ENABLED,      "enabled",              "[tiling] enabled",                 "AXUIElement + Tap",      "Enable global window-tiling keyboard shortcuts." },
    { TAB_TILING,   ROW_TILE_SNAP_AREAS,   "snap_areas",           "[tiling] snap_areas",              "Drag-to-Edge Snap",      "Drag a window to any screen edge or corner to snap." },
    { TAB_TILING,   ROW_TILE_GAP,          "gap",                  "[tiling] gap",                     "AXUIElement Geometry",   "Window & screen edge gap in pixels (0..64)." },
    { TAB_TILING,   ROW_TILE_MAXIMIZE,     "maximize",             "[tiling] maximize",                "Maximize (100%)",        "Toggle default shortcut (ctrl+opt+return)." },
    { TAB_TILING,   ROW_TILE_MAX_HEIGHT,   "maximize_height",      "[tiling] maximize_height",         "Maximize Height",        "Toggle default shortcut (ctrl+opt+shift+up)." },
    { TAB_TILING,   ROW_TILE_LEFT,         "left",                 "[tiling] left",                    "Halves (Left 50%)",      "Toggle default shortcut (ctrl+opt+left)." },
    { TAB_TILING,   ROW_TILE_RIGHT,        "right",                "[tiling] right",                   "Halves (Right 50%)",     "Toggle default shortcut (ctrl+opt+right)." },
    { TAB_TILING,   ROW_TILE_TOP,          "top",                  "[tiling] top",                     "Halves (Top 50%)",       "Toggle default shortcut (ctrl+opt+up)." },
    { TAB_TILING,   ROW_TILE_BOTTOM,       "bottom",               "[tiling] bottom",                  "Halves (Bottom 50%)",    "Toggle default shortcut (ctrl+opt+down)." },
    { TAB_TILING,   ROW_TILE_TOP_LEFT,     "top_left",             "[tiling] top_left",                "Corners (Top-Left)",     "Toggle default shortcut (ctrl+opt+u)." },
    { TAB_TILING,   ROW_TILE_TOP_RIGHT,    "top_right",            "[tiling] top_right",               "Corners (Top-Right)",    "Toggle default shortcut (ctrl+opt+i)." },
    { TAB_TILING,   ROW_TILE_BOTTOM_LEFT,  "bottom_left",          "[tiling] bottom_left",             "Corners (Bottom-Left)",  "Toggle default shortcut (ctrl+opt+j)." },
    { TAB_TILING,   ROW_TILE_BOTTOM_RIGHT, "bottom_right",         "[tiling] bottom_right",            "Corners (Bottom-Right)", "Toggle default shortcut (ctrl+opt+k)." },
    { TAB_TILING,   ROW_TILE_FIRST_THIRD,  "first_third",          "[tiling] first_third",             "Thirds (1st Third)",     "Toggle default shortcut (ctrl+opt+d)." },
    { TAB_TILING,   ROW_TILE_NEXT_DISP,    "next_display_centered","[tiling] next_display_centered",   "Display (Next Ctr)",     "Toggle default shortcut (ctrl+opt+cmd+right)." },
    { TAB_TILING,   ROW_TILE_PREV_DISP,    "prev_display_centered","[tiling] prev_display_centered",   "Display (Prev Ctr)",     "Toggle default shortcut (ctrl+opt+cmd+left)." },
    { TAB_TILING,   ROW_TILE_LARGER,       "larger",               "[tiling] larger",                  "Size (+40px)",           "Toggle default shortcut (ctrl+opt+=)." },
    { TAB_TILING,   ROW_TILE_SMALLER,      "smaller",              "[tiling] smaller",                 "Size (-40px)",           "Toggle default shortcut (ctrl+opt+-)." },
    { TAB_TILING,   ROW_TILE_CENTER,       "move_to_center",       "[tiling] move_to_center",          "Other (Center)",         "Toggle default shortcut (ctrl+opt+c)." },
    { TAB_TILING,   ROW_TILE_RESTORE,      "restore",              "[tiling] restore",                 "Other (Restore)",        "Toggle default shortcut (ctrl+opt+delete)." },

    { TAB_TRACKPAD, ROW_TP_ENABLED,        "enabled",              "[trackpad] enabled",               "MultitouchSupport",      "Enable built-in / Magic Trackpad gestures." },
    { TAB_TRACKPAD, ROW_TP_CLICK_3,        "click_3",              "[trackpad] click_3",               "Three Touch Click",      "Click with 3 fingers (default: middle_click)." },
    { TAB_TRACKPAD, ROW_TP_TAP_3,          "tap_3",                "[trackpad] tap_3",                 "Three Touch Tap",        "Light tap with 3 fingers." },
    { TAB_TRACKPAD, ROW_TP_CLICK_4,        "click_4",              "[trackpad] click_4",               "Four Touch Click",       "Click with 4 fingers." },
    { TAB_TRACKPAD, ROW_TP_TAP_4,          "tap_4",                "[trackpad] tap_4",                 "Four Touch Tap",         "Light tap with 4 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_3_UP,     "swipe_3_up",           "[trackpad] swipe_3_up",            "Three Touch Swipe",      "Swipe up with 3 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_3_DOWN,   "swipe_3_down",         "[trackpad] swipe_3_down",          "Three Touch Swipe",      "Swipe down with 3 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_3_LEFT,   "swipe_3_left",         "[trackpad] swipe_3_left",          "Three Touch Swipe",      "Swipe left with 3 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_3_RIGHT,  "swipe_3_right",        "[trackpad] swipe_3_right",         "Three Touch Swipe",      "Swipe right with 3 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_4_UP,     "swipe_4_up",           "[trackpad] swipe_4_up",            "Four Touch Swipe",       "Swipe up with 4 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_4_DOWN,   "swipe_4_down",         "[trackpad] swipe_4_down",          "Four Touch Swipe",       "Swipe down with 4 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_4_LEFT,   "swipe_4_left",         "[trackpad] swipe_4_left",          "Four Touch Swipe",       "Swipe left with 4 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_4_RIGHT,  "swipe_4_right",        "[trackpad] swipe_4_right",         "Four Touch Swipe",       "Swipe right with 4 fingers." },
    { TAB_TRACKPAD, ROW_TP_SWIPE_2_EDGE,   "swipe_2_left_edge",    "[trackpad] swipe_2_left_edge",     "Two Touch Edge",         "Swipe 2 fingers from left trackpad edge." },
    { TAB_TRACKPAD, ROW_TP_REST1_LEFT,     "rest_1_tap_1_left",    "[trackpad] rest_1_tap_1_left",     "Two Touch TipTap",       "Rest 1 finger, tap 1 to the left." },
    { TAB_TRACKPAD, ROW_TP_REST1_RIGHT,    "rest_1_tap_1_right",   "[trackpad] rest_1_tap_1_right",    "Two Touch TipTap",       "Rest 1 finger, tap 1 to the right." },

    { TAB_BSP,      ROW_BSP_ENABLED,       "enabled",              "[bsp] enabled",                    "Auto BSP / Stack",       "Enable automatic yabai+skhd style window tiling." },
    { TAB_BSP,      ROW_BSP_LAYOUT,        "layout",               "[bsp] layout",                     "BSP / Stack / Float",    "Active tiling mode: bsp, stack, or float." },
    { TAB_BSP,      ROW_BSP_FFM,           "focus_follows_mouse",  "[bsp] focus_follows_mouse",        "Hover Focus",            "Focus tiled window under cursor (off/autofocus/autoraise)." },
    { TAB_BSP,      ROW_BSP_GAP,           "window_gap",           "[bsp] window_gap",                 "Inner Gap (px)",         "Gap between tiled sibling windows (0..64)." },
    { TAB_BSP,      ROW_BSP_PAD_TOP,       "top_padding",          "[bsp] top_padding",                "Outer Padding",          "Top display margin in pixels (0..64)." },
    { TAB_BSP,      ROW_BSP_PAD_BOTTOM,    "bottom_padding",       "[bsp] bottom_padding",             "Outer Padding",          "Bottom display margin in pixels (0..64)." },
    { TAB_BSP,      ROW_BSP_PAD_LEFT,      "left_padding",         "[bsp] left_padding",               "Outer Padding",          "Left display margin in pixels (0..64)." },
    { TAB_BSP,      ROW_BSP_PAD_RIGHT,     "right_padding",        "[bsp] right_padding",              "Outer Padding",          "Right display margin in pixels (0..64)." },
    { TAB_BSP,      ROW_BSP_RATIO,         "split_ratio",          "[bsp] split_ratio",                "BSP Split Ratio",        "Default binary split ratio (0.10..0.90)." },
    { TAB_BSP,      ROW_DAEMON_MENUBAR,    "menubar",              "[daemon] menubar",                 "NSStatusItem",           "Show battery % and BSP layout in macOS menu bar." },
};

static const size_t k_item_count = sizeof(k_items) / sizeof(k_items[0]);

static struct termios g_orig_term;
static bool g_term_raw = false;
static volatile sig_atomic_t g_resized = 0;
static volatile sig_atomic_t g_quit = 0;

static bool detect_macos_dark_mode(void) {
    CFPropertyListRef style = CFPreferencesCopyAppValue(CFSTR("AppleInterfaceStyle"),
                                                        kCFPreferencesAnyApplication);
    bool dark = false;
    if (style) {
        if (CFGetTypeID(style) == CFStringGetTypeID() &&
            CFStringCompare((CFStringRef)style, CFSTR("Dark"), kCFCompareCaseInsensitive) == kCFCompareEqualTo) {
            dark = true;
        }
        CFRelease(style);
    }
    return dark;
}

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
    fputs(ESC_ALT_ON ESC_HIDE_CUR ESC_CLEAR, stdout);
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
                dev->pid = info->product_id;
                dev->ver_maj = maj;
                dev->ver_min = min;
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

static action_kind_t cycle_action(action_kind_t cur, int delta) {
    int n = (int)ACTION_COUNT;
    return (action_kind_t)(((int)cur + delta + n) % n);
}

static void modify_item(logid_config_t *cfg, row_id_t id, int delta) {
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
        case ROW_TILE_ENABLED:
            cfg->tiling_enabled = !cfg->tiling_enabled;
            break;
        case ROW_TILE_SNAP_AREAS:
            cfg->tiling_snap_areas = !cfg->tiling_snap_areas;
            break;
        case ROW_TILE_GAP: {
            int v = cfg->tiling_gap + delta * 2;
            if (v < 0) v = 0;
            if (v > 64) v = 64;
            cfg->tiling_gap = v;
            break;
        }
        case ROW_TP_ENABLED:       cfg->trackpad_enabled = !cfg->trackpad_enabled; break;
        case ROW_TP_CLICK_3:       cfg->trackpad_gestures[TP_CLICK_3] = cycle_action(cfg->trackpad_gestures[TP_CLICK_3], delta); break;
        case ROW_TP_TAP_3:         cfg->trackpad_gestures[TP_TAP_3] = cycle_action(cfg->trackpad_gestures[TP_TAP_3], delta); break;
        case ROW_TP_CLICK_4:       cfg->trackpad_gestures[TP_CLICK_4] = cycle_action(cfg->trackpad_gestures[TP_CLICK_4], delta); break;
        case ROW_TP_TAP_4:         cfg->trackpad_gestures[TP_TAP_4] = cycle_action(cfg->trackpad_gestures[TP_TAP_4], delta); break;
        case ROW_TP_SWIPE_3_UP:    cfg->trackpad_gestures[TP_SWIPE_3_UP] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_3_UP], delta); break;
        case ROW_TP_SWIPE_3_DOWN:  cfg->trackpad_gestures[TP_SWIPE_3_DOWN] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_3_DOWN], delta); break;
        case ROW_TP_SWIPE_3_LEFT:  cfg->trackpad_gestures[TP_SWIPE_3_LEFT] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_3_LEFT], delta); break;
        case ROW_TP_SWIPE_3_RIGHT: cfg->trackpad_gestures[TP_SWIPE_3_RIGHT] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_3_RIGHT], delta); break;
        case ROW_TP_SWIPE_4_UP:    cfg->trackpad_gestures[TP_SWIPE_4_UP] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_4_UP], delta); break;
        case ROW_TP_SWIPE_4_DOWN:  cfg->trackpad_gestures[TP_SWIPE_4_DOWN] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_4_DOWN], delta); break;
        case ROW_TP_SWIPE_4_LEFT:  cfg->trackpad_gestures[TP_SWIPE_4_LEFT] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_4_LEFT], delta); break;
        case ROW_TP_SWIPE_4_RIGHT: cfg->trackpad_gestures[TP_SWIPE_4_RIGHT] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_4_RIGHT], delta); break;
        case ROW_TP_SWIPE_2_EDGE:  cfg->trackpad_gestures[TP_SWIPE_2_LEFT_EDGE] = cycle_action(cfg->trackpad_gestures[TP_SWIPE_2_LEFT_EDGE], delta); break;
        case ROW_TP_REST1_LEFT:    cfg->trackpad_gestures[TP_REST_1_TAP_1_LEFT] = cycle_action(cfg->trackpad_gestures[TP_REST_1_TAP_1_LEFT], delta); break;
        case ROW_TP_REST1_RIGHT:   cfg->trackpad_gestures[TP_REST_1_TAP_1_RIGHT] = cycle_action(cfg->trackpad_gestures[TP_REST_1_TAP_1_RIGHT], delta); break;
        case ROW_BSP_ENABLED:      cfg->bsp.enabled = !cfg->bsp.enabled; break;
        case ROW_BSP_LAYOUT:       cfg->bsp.layout = (bsp_layout_t)(((int)cfg->bsp.layout + delta + 3) % 3); break;
        case ROW_BSP_FFM:          cfg->bsp.focus_follows_mouse = (bsp_ffm_t)(((int)cfg->bsp.focus_follows_mouse + delta + 3) % 3); break;
        case ROW_BSP_GAP: {
            int v = cfg->bsp.window_gap + delta * 2;
            if (v < 0) v = 0;
            if (v > 64) v = 64;
            cfg->bsp.window_gap = v;
            break;
        }
        case ROW_BSP_PAD_TOP: {
            int v = cfg->bsp.top_padding + delta * 2;
            if (v < 0) v = 0;
            if (v > 64) v = 64;
            cfg->bsp.top_padding = v;
            break;
        }
        case ROW_BSP_PAD_BOTTOM: {
            int v = cfg->bsp.bottom_padding + delta * 2;
            if (v < 0) v = 0;
            if (v > 64) v = 64;
            cfg->bsp.bottom_padding = v;
            break;
        }
        case ROW_BSP_PAD_LEFT: {
            int v = cfg->bsp.left_padding + delta * 2;
            if (v < 0) v = 0;
            if (v > 64) v = 64;
            cfg->bsp.left_padding = v;
            break;
        }
        case ROW_BSP_PAD_RIGHT: {
            int v = cfg->bsp.right_padding + delta * 2;
            if (v < 0) v = 0;
            if (v > 64) v = 64;
            cfg->bsp.right_padding = v;
            break;
        }
        case ROW_BSP_RATIO: {
            double v = cfg->bsp.split_ratio + delta * 0.05;
            if (v < 0.10) v = 0.10;
            if (v > 0.90) v = 0.90;
            cfg->bsp.split_ratio = v;
            break;
        }
        case ROW_DAEMON_MENUBAR:   cfg->menubar_enabled = !cfg->menubar_enabled; break;
        default: {
            /* Toggle tiling shortcut between default and disabled */
            tile_action_t ta = TILE_NONE;
            if (id == ROW_TILE_MAXIMIZE) ta = TILE_MAXIMIZE;
            else if (id == ROW_TILE_MAX_HEIGHT) ta = TILE_MAXIMIZE_HEIGHT;
            else if (id == ROW_TILE_LEFT) ta = TILE_LEFT;
            else if (id == ROW_TILE_RIGHT) ta = TILE_RIGHT;
            else if (id == ROW_TILE_TOP) ta = TILE_TOP;
            else if (id == ROW_TILE_BOTTOM) ta = TILE_BOTTOM;
            else if (id == ROW_TILE_TOP_LEFT) ta = TILE_TOP_LEFT;
            else if (id == ROW_TILE_TOP_RIGHT) ta = TILE_TOP_RIGHT;
            else if (id == ROW_TILE_BOTTOM_LEFT) ta = TILE_BOTTOM_LEFT;
            else if (id == ROW_TILE_BOTTOM_RIGHT) ta = TILE_BOTTOM_RIGHT;
            else if (id == ROW_TILE_FIRST_THIRD) ta = TILE_FIRST_THIRD;
            else if (id == ROW_TILE_NEXT_DISP) ta = TILE_NEXT_DISPLAY_CENTERED;
            else if (id == ROW_TILE_PREV_DISP) ta = TILE_PREV_DISPLAY_CENTERED;
            else if (id == ROW_TILE_LARGER) ta = TILE_LARGER;
            else if (id == ROW_TILE_SMALLER) ta = TILE_SMALLER;
            else if (id == ROW_TILE_CENTER) ta = TILE_MOVE_TO_CENTER;
            else if (id == ROW_TILE_RESTORE) ta = TILE_RESTORE;
            if (ta != TILE_NONE) {
                if (cfg->tile_shortcuts[ta].enabled) {
                    cfg->tile_shortcuts[ta].enabled = false;
                } else {
                    const tile_meta_t *m = tile_get_meta(ta);
                    if (m && m->default_shortcut) tile_parse_shortcut(m->default_shortcut, &cfg->tile_shortcuts[ta]);
                }
            }
            break;
        }
    }
}

static size_t tab_items(ui_tab_t tab, size_t *out, size_t cap) {
    size_t n = 0;
    for (size_t i = 0; i < k_item_count && n < cap; i++) {
        if (k_items[i].tab == tab) out[n++] = i;
    }
    return n;
}

static int utf8_cols(const char *s) {
    int c = 0;
    for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
        if ((*p & 0xC0) != 0x80) c++;
    }
    return c;
}

static void move_to(int r, int c) {
    printf("\x1b[%d;%dH", r, c);
}

static void print_rep(const char *s, int n) {
    for (int i = 0; i < n; i++) fputs(s, stdout);
}

static void print_clip(const char *s, int max_cols) {
    int cols = 0;
    const unsigned char *p = (const unsigned char *)s;
    while (*p && cols < max_cols) {
        unsigned char b = *p;
        int len = 1;
        if ((b & 0xE0) == 0xC0) len = 2;
        else if ((b & 0xF0) == 0xE0) len = 3;
        else if ((b & 0xF8) == 0xF0) len = 4;
        for (int i = 0; i < len && p[i]; i++) putchar(p[i]);
        p += len;
        cols++;
    }
}

/* Draw a btop-style rounded box at (row, col) with size (h, w) and embedded title */
static void draw_box(int row, int col, int h, int w, const char *border_col,
                     const char *sup, const char *title, const char *right_tag,
                     const btop_theme_t *th) {
    if (h < 2 || w < 4) return;
    int inner = w - 2;

    /* Top border: ╭─¹title─────────[right_tag]─╮ */
    move_to(row, col);
    fputs(border_col, stdout);
    fputs("╭─", stdout);
    int used = 1;
    if (sup && *sup) {
        printf("%s%s", th->hi, sup);
        used += utf8_cols(sup);
    }
    if (title && *title) {
        printf("%s%s", th->title, title);
        used += utf8_cols(title);
    }
    fputs(border_col, stdout);

    int rlen = (right_tag && *right_tag) ? (utf8_cols(right_tag) + 3) : 0;
    int dash = inner - used - rlen;
    if (dash < 0) dash = 0;
    print_rep("─", dash);
    if (right_tag && *right_tag) {
        printf("[%s%s%s]─", th->dim, right_tag, border_col);
    }
    fputs("╮", stdout);

    /* Side walls + cleared interior */
    for (int r = 1; r < h - 1; r++) {
        move_to(row + r, col);
        fputs(border_col, stdout);
        fputs("│", stdout);
        fputs(th->bg, stdout);
        print_rep(" ", inner);
        fputs(border_col, stdout);
        fputs("│", stdout);
    }

    /* Bottom border */
    move_to(row + h - 1, col);
    fputs(border_col, stdout);
    fputs("╰", stdout);
    print_rep("─", inner);
    fputs("╯", stdout);
}

/* Draw a btop-style segmented gradient meter: ■■■■■■■■□□□□ */
static void draw_meter(int val, int min_v, int max_v, int width,
                       bool invert_color, const btop_theme_t *th) {
    int filled = 0;
    if (max_v > min_v) {
        filled = ((val - min_v) * width + (max_v - min_v) / 2) / (max_v - min_v);
        if (filled < 0) filled = 0;
        if (filled > width) filled = width;
    }
    for (int i = 0; i < width; i++) {
        if (i < filled) {
            int pct = (i * 100) / (width > 1 ? width - 1 : 1);
            const char *c;
            if (invert_color) {
                /* Battery: low=red, mid=yellow, high=green */
                int vpct = (max_v > min_v) ? ((val - min_v) * 100) / (max_v - min_v) : 0;
                c = (vpct <= 15) ? th->low : (vpct <= 40 ? th->mid : th->ok);
            } else {
                /* Load/DPI/level gradient: green -> yellow -> red */
                c = (pct < 55) ? th->ok : (pct < 82 ? th->mid : th->low);
            }
            fputs(c, stdout);
            fputs("■", stdout);
        } else {
            fputs(th->meter_off, stdout);
            fputs("□", stdout);
        }
    }
    fputs(th->fg, stdout);
}

static void format_plain_val(const logid_config_t *cfg, row_id_t id, char *buf, size_t cap) {
    switch (id) {
        case ROW_DPI:               snprintf(buf, cap, "%u DPI", cfg->has_dpi ? cfg->dpi : 1600); break;
        case ROW_SMARTSHIFT_MODE:   snprintf(buf, cap, "%s", cfg->smartshift_mode == 1 ? "freespin" : "ratchet"); break;
        case ROW_SMARTSHIFT_THRESH: snprintf(buf, cap, "%u%s", cfg->smartshift_threshold, cfg->smartshift_threshold == 255 ? " (off)" : ""); break;
        case ROW_SMARTSHIFT_TORQUE: snprintf(buf, cap, "%u%%", cfg->smartshift_torque); break;
        case ROW_HIRES:             snprintf(buf, cap, "%s", cfg->hires ? "ON" : "OFF"); break;
        case ROW_INVERT_SCROLL:     snprintf(buf, cap, "%s", cfg->invert_scroll ? "ON" : "OFF"); break;
        case ROW_THUMBWHEEL_MODE:   snprintf(buf, cap, "%s", cfg->thumbwheel_volume ? "volume" : "horizontal"); break;
        case ROW_INVERT_THUMB:      snprintf(buf, cap, "%s", cfg->invert_thumbwheel ? "ON" : "OFF"); break;
        case ROW_GEST_THRESH:       snprintf(buf, cap, "%d px", cfg->gesture_threshold > 0 ? cfg->gesture_threshold : 50); break;
        case ROW_GEST_CLICK:        snprintf(buf, cap, "%s", action_name(cfg->gesture_click)); break;
        case ROW_GEST_UP:           snprintf(buf, cap, "%s", action_name(cfg->gesture_up)); break;
        case ROW_GEST_DOWN:         snprintf(buf, cap, "%s", action_name(cfg->gesture_down)); break;
        case ROW_GEST_LEFT:         snprintf(buf, cap, "%s", action_name(cfg->gesture_left)); break;
        case ROW_GEST_RIGHT:        snprintf(buf, cap, "%s", action_name(cfg->gesture_right)); break;
        case ROW_BTN_MODE_SHIFT:    snprintf(buf, cap, "%s", action_name(cfg->btn_mode_shift)); break;
        case ROW_BTN_BACK:          snprintf(buf, cap, "%s", action_name(cfg->btn_back)); break;
        case ROW_BTN_FORWARD:       snprintf(buf, cap, "%s", action_name(cfg->btn_forward)); break;
        case ROW_BTN_MIDDLE:        snprintf(buf, cap, "%s", action_name(cfg->btn_middle)); break;
        case ROW_FN_LOCK:           snprintf(buf, cap, "%s", cfg->fn_lock ? "ON" : "OFF"); break;
        case ROW_BACKLIGHT:         snprintf(buf, cap, "%s", cfg->backlight_enabled ? "ON" : "OFF"); break;
        case ROW_BACKLIGHT_LVL:     snprintf(buf, cap, "%u / 7", cfg->backlight_level); break;
        case ROW_OS_LAYOUT:         snprintf(buf, cap, "%s", cfg->os_layout == 0 ? "macOS (0)" : "Win/Linux (1)"); break;
        case ROW_DISABLE_KEYS:      snprintf(buf, cap, "0x%02X", cfg->disable_keys_mask); break;
        case ROW_TILE_ENABLED:      snprintf(buf, cap, "%s", cfg->tiling_enabled ? "ON" : "OFF"); break;
        case ROW_TILE_SNAP_AREAS:   snprintf(buf, cap, "%s", cfg->tiling_snap_areas ? "ON" : "OFF"); break;
        case ROW_TILE_GAP:          snprintf(buf, cap, "%d px", cfg->tiling_gap); break;
        case ROW_TILE_MAXIMIZE:     tile_format_shortcut(&cfg->tile_shortcuts[TILE_MAXIMIZE], buf, cap); break;
        case ROW_TILE_MAX_HEIGHT:   tile_format_shortcut(&cfg->tile_shortcuts[TILE_MAXIMIZE_HEIGHT], buf, cap); break;
        case ROW_TILE_LEFT:         tile_format_shortcut(&cfg->tile_shortcuts[TILE_LEFT], buf, cap); break;
        case ROW_TILE_RIGHT:        tile_format_shortcut(&cfg->tile_shortcuts[TILE_RIGHT], buf, cap); break;
        case ROW_TILE_TOP:          tile_format_shortcut(&cfg->tile_shortcuts[TILE_TOP], buf, cap); break;
        case ROW_TILE_BOTTOM:       tile_format_shortcut(&cfg->tile_shortcuts[TILE_BOTTOM], buf, cap); break;
        case ROW_TILE_TOP_LEFT:     tile_format_shortcut(&cfg->tile_shortcuts[TILE_TOP_LEFT], buf, cap); break;
        case ROW_TILE_TOP_RIGHT:    tile_format_shortcut(&cfg->tile_shortcuts[TILE_TOP_RIGHT], buf, cap); break;
        case ROW_TILE_BOTTOM_LEFT:  tile_format_shortcut(&cfg->tile_shortcuts[TILE_BOTTOM_LEFT], buf, cap); break;
        case ROW_TILE_BOTTOM_RIGHT: tile_format_shortcut(&cfg->tile_shortcuts[TILE_BOTTOM_RIGHT], buf, cap); break;
        case ROW_TILE_FIRST_THIRD:  tile_format_shortcut(&cfg->tile_shortcuts[TILE_FIRST_THIRD], buf, cap); break;
        case ROW_TILE_NEXT_DISP:    tile_format_shortcut(&cfg->tile_shortcuts[TILE_NEXT_DISPLAY_CENTERED], buf, cap); break;
        case ROW_TILE_PREV_DISP:    tile_format_shortcut(&cfg->tile_shortcuts[TILE_PREV_DISPLAY_CENTERED], buf, cap); break;
        case ROW_TILE_LARGER:       tile_format_shortcut(&cfg->tile_shortcuts[TILE_LARGER], buf, cap); break;
        case ROW_TILE_SMALLER:      tile_format_shortcut(&cfg->tile_shortcuts[TILE_SMALLER], buf, cap); break;
        case ROW_TILE_CENTER:       tile_format_shortcut(&cfg->tile_shortcuts[TILE_MOVE_TO_CENTER], buf, cap); break;
        case ROW_TILE_RESTORE:      tile_format_shortcut(&cfg->tile_shortcuts[TILE_RESTORE], buf, cap); break;
        case ROW_TP_ENABLED:        snprintf(buf, cap, "%s", cfg->trackpad_enabled ? "ON" : "OFF"); break;
        case ROW_TP_CLICK_3:        snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_CLICK_3])); break;
        case ROW_TP_TAP_3:          snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_TAP_3])); break;
        case ROW_TP_CLICK_4:        snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_CLICK_4])); break;
        case ROW_TP_TAP_4:          snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_TAP_4])); break;
        case ROW_TP_SWIPE_3_UP:     snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_3_UP])); break;
        case ROW_TP_SWIPE_3_DOWN:   snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_3_DOWN])); break;
        case ROW_TP_SWIPE_3_LEFT:   snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_3_LEFT])); break;
        case ROW_TP_SWIPE_3_RIGHT:  snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_3_RIGHT])); break;
        case ROW_TP_SWIPE_4_UP:     snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_4_UP])); break;
        case ROW_TP_SWIPE_4_DOWN:   snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_4_DOWN])); break;
        case ROW_TP_SWIPE_4_LEFT:   snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_4_LEFT])); break;
        case ROW_TP_SWIPE_4_RIGHT:  snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_4_RIGHT])); break;
        case ROW_TP_SWIPE_2_EDGE:   snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_SWIPE_2_LEFT_EDGE])); break;
        case ROW_TP_REST1_LEFT:     snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_REST_1_TAP_1_LEFT])); break;
        case ROW_TP_REST1_RIGHT:    snprintf(buf, cap, "%s", action_name(cfg->trackpad_gestures[TP_REST_1_TAP_1_RIGHT])); break;
        case ROW_BSP_ENABLED:       snprintf(buf, cap, "%s", cfg->bsp.enabled ? "ON" : "OFF"); break;
        case ROW_BSP_LAYOUT:        snprintf(buf, cap, "%s", bsp_layout_name(cfg->bsp.layout)); break;
        case ROW_BSP_FFM:           snprintf(buf, cap, "%s", bsp_ffm_name(cfg->bsp.focus_follows_mouse)); break;
        case ROW_BSP_GAP:           snprintf(buf, cap, "%d px", cfg->bsp.window_gap); break;
        case ROW_BSP_PAD_TOP:       snprintf(buf, cap, "%d px", cfg->bsp.top_padding); break;
        case ROW_BSP_PAD_BOTTOM:    snprintf(buf, cap, "%d px", cfg->bsp.bottom_padding); break;
        case ROW_BSP_PAD_LEFT:      snprintf(buf, cap, "%d px", cfg->bsp.left_padding); break;
        case ROW_BSP_PAD_RIGHT:     snprintf(buf, cap, "%d px", cfg->bsp.right_padding); break;
        case ROW_BSP_RATIO:         snprintf(buf, cap, "%.2f", cfg->bsp.split_ratio); break;
        case ROW_DAEMON_MENUBAR:    snprintf(buf, cap, "%s", cfg->menubar_enabled ? "ON" : "OFF"); break;
    }
}

static bool signal_daemon_reload(void) {
    FILE *f = fopen("/tmp/logid-c.pid", "r");
    if (!f) return false;
    int pid = 0;
    bool ok = (fscanf(f, "%d", &pid) == 1 && pid > 1 && kill((pid_t)pid, SIGHUP) == 0);
    fclose(f);
    return ok;
}

static void render(const logid_config_t *cfg, const live_device_t *dev,
                   const char *resolved_path, ui_tab_t tab, size_t sel,
                   bool dirty, bool confirm_quit, const btop_theme_t *th,
                   const char *status_msg, const char *status_time, int status_kind) {
    struct winsize ws = {.ws_row = 28, .ws_col = 100};
    ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws);
    int rows = ws.ws_row > 14 ? ws.ws_row : 24;
    int cols = ws.ws_col > 56 ? ws.ws_col : 80;

    /* Fill entire screen background cleanly */
    fputs(th->bg, stdout);

    /* Shorten path with ~ */
    const char *home = getenv("HOME");
    char short_path[128];
    const char *disp_path = resolved_path;
    if (home && strncmp(resolved_path, home, strlen(home)) == 0) {
        snprintf(short_path, sizeof(short_path), "~%s", resolved_path + strlen(home));
        disp_path = short_path;
    }

    /* ── 1. Top Full-Width Device Box (height 4) ─────────────────────────── */
    int top_h = 4;
    char top_tag[96];
    snprintf(top_tag, sizeof(top_tag), "%s %s", dirty ? "MODIFIED" : "SAVED", th->name);
    draw_box(1, 1, top_h, cols, th->box_dev, "¹", "logid-c", top_tag, th);

    /* Line 2 inside top box: Device identity + HID++ version + config path */
    move_to(2, 3);
    if (dev->found) {
        printf("%s● %s%s%s  %sHID++ %u.%u  PID 0x%04X  %s",
               th->ok, th->title, dev->name, th->fg,
               th->dim, dev->ver_maj, dev->ver_min, dev->pid, dev->transport);
    } else {
        printf("%s○ No Logitech HID++ device detected%s", th->mid, th->fg);
    }
    int path_w = utf8_cols(disp_path);
    if (cols - path_w - 3 > 48) {
        move_to(2, cols - path_w - 2);
        printf("%s%s", th->dim, disp_path);
    }

    /* Line 3 inside top box: Live Battery + DPI + SmartShift + Wheel meters */
    move_to(3, 3);
    if (dev->found) {
        if (dev->bat.present) {
            printf("%sBAT ", th->dim);
            draw_meter(dev->bat.level, 0, 100, 12, true, th);
            const char *bc = (dev->bat.level <= 15) ? th->low : (dev->bat.level <= 40 ? th->mid : th->ok);
            printf(" %s%3u%%%s   ", bc, dev->bat.level, dev->bat.charging ? "+" : "");
        }
        if (dev->has_dpi) {
            printf("%sDPI ", th->dim);
            draw_meter(dev->dpi, 200, 4000, 10, false, th);
            printf(" %s%u%s   ", th->val, dev->dpi, th->fg);
        }
        if (dev->ss.supported) {
            printf("%sWHEEL %s%s%s (thr:%u)   ",
                   th->dim, th->val,
                   dev->ss.wheel_mode == 1 ? "freespin" : "ratchet",
                   th->dim, dev->ss.auto_disengage);
        }
        if (dev->hw.supported) {
            printf("%sINV:%s%s", th->dim, dev->hw.invert ? th->ok : th->off,
                   dev->hw.invert ? "ON" : "OFF");
        }
    } else {
        printf("%sConnect an MX Master or MX Keys and press 'r' to refresh.", th->dim);
    }

    /* ── 2. Middle Split Panes (fills rows 5..rows) ──────────────────────── */
    int body_top = top_h + 1;
    int body_h = rows - top_h;
    if (body_h < 10) body_h = 10;

    bool split = (cols >= 78);
    int left_w = split ? (cols * 62) / 100 : cols;
    int right_w = split ? (cols - left_w) : 0;
    int right_col = left_w + 1;

    /* Left Pane: Settings Box */
    draw_box(body_top, 1, body_h, left_w, th->box_set, "²", "config", "Tab / 1-6", th);

    /* Tab bar inside Settings Box (row body_top + 1) */
    move_to(body_top + 1, 3);
    for (int t = 0; t < TAB_COUNT; t++) {
        if ((ui_tab_t)t == tab) {
            printf("%s %d %s %s ", th->tab_on, t + 1, k_tab_names[t], th->bg);
        } else {
            printf("%s %d %s %s ", th->tab_off, t + 1, k_tab_names[t], th->bg);
        }
    }

    /* Divider under tab bar */
    move_to(body_top + 2, 2);
    fputs(th->box_set, stdout);
    print_rep("─", left_w - 2);

    /* Items list (scrollable when tab has more rows than list_h) */
    size_t idxs[32];
    size_t count = tab_items(tab, idxs, 32);
    int inner_w = left_w - 4;
    int list_h = body_h - 4;
    size_t scroll = 0;
    if (list_h > 0 && sel >= (size_t)list_h) {
        scroll = sel - (size_t)list_h + 1;
    }

    for (int row_i = 0; row_i < list_h && (scroll + (size_t)row_i) < count; row_i++) {
        size_t i = scroll + (size_t)row_i;
        const ui_item_t *it = &k_items[idxs[i]];
        bool is_sel = (i == sel);
        int r = body_top + 3 + row_i;
        move_to(r, 3);

        char val[64];
        format_plain_val(cfg, it->id, val, sizeof(val));

        if (is_sel) {
            fputs(th->sel, stdout);
            printf(" ▸ %-21s", it->label);
            int rem = inner_w - 24;
            if (rem < 8) rem = 8;
            char disp[72];
            snprintf(disp, sizeof(disp), "‹ %s ›", val);
            int vlen = utf8_cols(disp);
            int pad = rem - vlen - 1;
            if (pad < 1) pad = 1;
            print_rep(" ", pad);
            fputs(disp, stdout);
            putchar(' ');
            fputs(th->bg, stdout);
        } else {
            printf("%s   %-21s", th->fg, it->label);
            int rem = inner_w - 24;
            if (rem < 8) rem = 8;

            /* Inline btop meter for numeric rows when wide enough */
            bool has_meter = (it->id == ROW_DPI || it->id == ROW_SMARTSHIFT_THRESH ||
                              it->id == ROW_SMARTSHIFT_TORQUE || it->id == ROW_GEST_THRESH ||
                              it->id == ROW_BACKLIGHT_LVL);
            if (has_meter && rem >= 22) {
                int m_w = 10;
                int vlen = utf8_cols(val);
                int pad = rem - m_w - 1 - vlen - 1;
                if (pad < 1) pad = 1;
                print_rep(" ", pad);
                if (it->id == ROW_DPI) draw_meter(cfg->has_dpi ? cfg->dpi : 1600, 200, 8000, m_w, false, th);
                else if (it->id == ROW_SMARTSHIFT_THRESH) draw_meter(cfg->smartshift_threshold, 1, 255, m_w, false, th);
                else if (it->id == ROW_SMARTSHIFT_TORQUE) draw_meter(cfg->smartshift_torque, 0, 100, m_w, false, th);
                else if (it->id == ROW_GEST_THRESH) draw_meter(cfg->gesture_threshold > 0 ? cfg->gesture_threshold : 50, 10, 500, m_w, false, th);
                else if (it->id == ROW_BACKLIGHT_LVL) draw_meter(cfg->backlight_level, 0, 7, m_w, false, th);
                printf(" %s%s ", th->val, val);
            } else {
                const char *vc = th->val;
                if (strcmp(val, "ON") == 0) vc = th->ok;
                else if (strcmp(val, "OFF") == 0 || strcmp(val, "none") == 0) vc = th->off;
                int vlen = utf8_cols(val);
                int pad = rem - vlen - 1;
                if (pad < 1) pad = 1;
                print_rep(" ", pad);
                printf("%s%s ", vc, val);
            }
        }
    }

    /* Bottom status inside Left Pane if narrow, or subtle confirm prompt */
    if (confirm_quit) {
        move_to(body_top + body_h - 2, 3);
        printf("%sUnsaved changes: %ss%s Save+Quit  %sd%s Discard  %sEsc%s Cancel",
               th->mid, th->hi, th->fg, th->hi, th->fg, th->hi, th->fg);
    } else if (!split && status_msg && *status_msg) {
        move_to(body_top + body_h - 2, 3);
        const char *sc = (status_kind > 0) ? th->ok : (status_kind < 0 ? th->low : th->dim);
        fputs(sc, stdout);
        print_clip(status_msg, inner_w);
    }

    /* ── 3. Right Stacked Panes (Inspector + Controls/Log) ───────────────── */
    if (split && count > 0) {
        const ui_item_t *cur = &k_items[idxs[sel]];
        int insp_h = body_h / 2;
        if (insp_h < 7) insp_h = 7;
        int ctrl_h = body_h - insp_h;
        int rw = right_w - 4;

        /* Top-Right: Inspector Box */
        draw_box(body_top, right_col, insp_h, right_w, th->box_insp, "³", "inspector", NULL, th);

        move_to(body_top + 1, right_col + 2);
        printf("%sKey     %s", th->dim, th->title);
        print_clip(cur->ini_key, rw - 8);

        move_to(body_top + 2, right_col + 2);
        printf("%sHID++   %s", th->dim, th->val);
        print_clip(cur->feature, rw - 8);

        char cur_val[64];
        format_plain_val(cfg, cur->id, cur_val, sizeof(cur_val));
        move_to(body_top + 3, right_col + 2);
        printf("%sValue   %s", th->dim, th->ok);
        print_clip(cur_val, rw - 8);

        /* Wrap description cleanly into available lines */
        const char *d = cur->desc;
        int line = 5;
        while (*d && line < insp_h - 1) {
            move_to(body_top + line, right_col + 2);
            fputs(th->dim, stdout);
            int take = 0;
            int last_sp = -1;
            while (d[take] && take < rw) {
                if (d[take] == ' ') last_sp = take;
                take++;
            }
            if (d[take] && last_sp > 0) take = last_sp;
            for (int k = 0; k < take; k++) putchar(d[k]);
            d += take;
            while (*d == ' ') d++;
            line++;
        }

        /* Bottom-Right: Controls & Status Box */
        int ctrl_top = body_top + insp_h;
        draw_box(ctrl_top, right_col, ctrl_h, right_w, th->box_ctrl, "⁴", "controls", NULL, th);

        int r = ctrl_top + 1;
        if (r < ctrl_top + ctrl_h - 1) {
            move_to(r++, right_col + 2);
            printf("%s↑↓ / jk  %sMove   %s←→ / Spc %sEdit", th->hi, th->dim, th->hi, th->dim);
        }
        if (r < ctrl_top + ctrl_h - 1) {
            move_to(r++, right_col + 2);
            printf("%sTab / 1-4 %sTabs  %st %sTheme (%s)", th->hi, th->dim, th->hi, th->dim, th->name);
        }
        if (r < ctrl_top + ctrl_h - 1) {
            move_to(r++, right_col + 2);
            printf("%ss %sSave   %sa %sSave+Apply   %sr %sReload", th->hi, th->dim, th->hi, th->dim, th->hi, th->dim);
        }
        if (r < ctrl_top + ctrl_h - 1) {
            move_to(r++, right_col + 2);
            printf("%sq / Esc  %sQuit", th->hi, th->dim);
        }

        /* Status log line near bottom of Controls box */
        if (ctrl_h >= 7 && status_msg && *status_msg) {
            move_to(ctrl_top + ctrl_h - 3, right_col + 1);
            fputs(th->box_ctrl, stdout);
            print_rep("─", right_w - 2);

            move_to(ctrl_top + ctrl_h - 2, right_col + 2);
            const char *sc = (status_kind > 0) ? th->ok : (status_kind < 0 ? th->low : th->dim);
            printf("%s%s %s", th->dim, status_time, sc);
            print_clip(status_msg, rw - 9);
        }
    }

    fflush(stdout);
}

static void stamp_time(char *buf, size_t cap) {
    time_t now = time(NULL);
    struct tm tm_now;
    localtime_r(&now, &tm_now);
    snprintf(buf, cap, "%02d:%02d:%02d", tm_now.tm_hour, tm_now.tm_min, tm_now.tm_sec);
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

    char *out_buf = malloc(65536);
    if (out_buf) setvbuf(stdout, out_buf, _IOFBF, 65536);

    signal(SIGWINCH, on_winch);
    signal(SIGINT, on_sigint);
    signal(SIGTERM, on_sigint);

    ui_tab_t tab = TAB_MOUSE;
    size_t sel = 0;
    bool dirty = !loaded;
    bool confirm_quit = false;
    bool dark_mode = detect_macos_dark_mode();
    char status[160];
    char status_time[16];
    int status_kind = 0;
    stamp_time(status_time, sizeof(status_time));
    snprintf(status, sizeof(status), "%s",
             loaded ? "Loaded config." : "New config (unsaved).");

    while (!g_quit) {
        size_t idxs[32];
        size_t count = tab_items(tab, idxs, 32);
        if (sel >= count && count > 0) sel = count - 1;

        const btop_theme_t *th = dark_mode ? &k_btop_dark : &k_btop_light;
        render(&cfg, &dev, resolved, tab, sel, dirty, confirm_quit, th, status, status_time, status_kind);

        unsigned char ch = 0;
        ssize_t n = read(STDIN_FILENO, &ch, 1);
        if (n <= 0) {
            if (g_resized) {
                g_resized = 0;
                fputs(ESC_CLEAR, stdout);
                continue;
            }
            break;
        }

        if (confirm_quit) {
            if (ch == 's' || ch == 'S') {
                if (config_save(&cfg, cfg_path)) signal_daemon_reload();
                break;
            } else if (ch == 'd' || ch == 'D' || ch == 'q' || ch == 'Q') {
                break;
            } else {
                confirm_quit = false;
                continue;
            }
        }

        if (ch == 'q' || ch == 'Q') {
            if (dirty) confirm_quit = true;
            else break;
        } else if (ch == '\t') {
            tab = (ui_tab_t)((tab + 1) % TAB_COUNT);
            sel = 0;
        } else if (ch >= '1' && ch <= '7') {
            tab = (ui_tab_t)(ch - '1');
            sel = 0;
        } else if (ch == 't' || ch == 'T') {
            dark_mode = !dark_mode;
            stamp_time(status_time, sizeof(status_time));
            snprintf(status, sizeof(status), "Theme -> %s", dark_mode ? "btop-dark" : "btop-light");
            status_kind = 0;
        } else if (ch == 'j') {
            if (sel + 1 < count) sel++;
        } else if (ch == 'k') {
            if (sel > 0) sel--;
        } else if (ch == 'h') {
            if (count > 0) {
                modify_item(&cfg, k_items[idxs[sel]].id, -1);
                dirty = true;
            }
        } else if (ch == 'l' || ch == ' ' || ch == '\r' || ch == '\n') {
            if (count > 0) {
                modify_item(&cfg, k_items[idxs[sel]].id, 1);
                dirty = true;
            }
        } else if (ch == 's' || ch == 'S') {
            stamp_time(status_time, sizeof(status_time));
            if (config_save(&cfg, cfg_path)) {
                dirty = false;
                bool reloaded = signal_daemon_reload();
                snprintf(status, sizeof(status), "%s",
                         reloaded ? "Saved + reloaded daemon." : "Saved config.");
                status_kind = 1;
            } else {
                snprintf(status, sizeof(status), "Write failed!");
                status_kind = -1;
            }
        } else if (ch == 'a' || ch == 'A') {
            stamp_time(status_time, sizeof(status_time));
            bool saved = config_save(&cfg, cfg_path);
            int applied = apply_config_live(&cfg);
            probe_live(&dev);
            if (saved) dirty = false;
            snprintf(status, sizeof(status), "%s + applied (%d dev)",
                     saved ? "Saved" : "Save err", applied);
            status_kind = saved ? 1 : -1;
        } else if (ch == 'r' || ch == 'R') {
            stamp_time(status_time, sizeof(status_time));
            config_init(&cfg);
            loaded = config_load(&cfg, cfg_path);
            probe_live(&dev);
            dirty = false;
            snprintf(status, sizeof(status), "Reloaded + refreshed.");
            status_kind = 1;
        } else if (ch == 0x1B) {
            struct termios cur_t;
            tcgetattr(STDIN_FILENO, &cur_t);
            struct termios nb = cur_t;
            nb.c_cc[VMIN] = 0;
            nb.c_cc[VTIME] = 1;
            tcsetattr(STDIN_FILENO, TCSANOW, &nb);

            unsigned char seq[2] = {0, 0};
            ssize_t r1 = read(STDIN_FILENO, &seq[0], 1);
            ssize_t r2 = (r1 == 1) ? read(STDIN_FILENO, &seq[1], 1) : 0;
            tcsetattr(STDIN_FILENO, TCSANOW, &cur_t);

            if (r1 == 0) {
                if (dirty) confirm_quit = true;
                else break;
            } else if (r1 == 1 && r2 == 1 && seq[0] == '[') {
                if (seq[1] == 'A' && sel > 0) sel--;
                else if (seq[1] == 'B' && sel + 1 < count) sel++;
                else if (seq[1] == 'C' && count > 0) {
                    modify_item(&cfg, k_items[idxs[sel]].id, 1);
                    dirty = true;
                } else if (seq[1] == 'D' && count > 0) {
                    modify_item(&cfg, k_items[idxs[sel]].id, -1);
                    dirty = true;
                } else if (seq[1] == 'Z') {
                    tab = (ui_tab_t)((tab + TAB_COUNT - 1) % TAB_COUNT);
                    sel = 0;
                }
            }
        }
    }

    term_restore();
    if (out_buf) {
        setvbuf(stdout, NULL, _IOLBF, 0);
        free(out_buf);
    }
    return 0;
}
