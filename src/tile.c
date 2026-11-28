#include "tile.h"
#include "inject.h"
#include "overlay.h"

#include <CoreFoundation/CoreFoundation.h>
#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Compact normalized grid specification for all fractional actions */
typedef struct {
    tile_action_t action;
    const char *name;
    const char *category;
    const char *default_sc;
    bool is_grid;
    double fx, fy, fw, fh;
} tile_spec_t;

static const tile_spec_t k_specs[TILE_COUNT] = {
    [TILE_NONE]                    = { TILE_NONE,                    "none",                    "None",     NULL, false, 0,0,0,0 },
    /* Maximize */
    [TILE_MAXIMIZE]                = { TILE_MAXIMIZE,                "maximize",                "Maximize", "ctrl+opt+return",     true, 0.0, 0.0, 1.0, 1.0 },
    [TILE_ALMOST_MAXIMIZE]         = { TILE_ALMOST_MAXIMIZE,         "almost_maximize",         "Maximize", NULL,                  true, 0.05, 0.05, 0.90, 0.90 },
    [TILE_MAXIMIZE_HEIGHT]         = { TILE_MAXIMIZE_HEIGHT,         "maximize_height",         "Maximize", "ctrl+opt+shift+up",   false, 0,0,0,0 },
    /* Halves */
    [TILE_LEFT]                    = { TILE_LEFT,                    "left",                    "Halves",   "ctrl+opt+left",       true, 0.0, 0.0, 0.5, 1.0 },
    [TILE_RIGHT]                   = { TILE_RIGHT,                   "right",                   "Halves",   "ctrl+opt+right",      true, 0.5, 0.0, 0.5, 1.0 },
    [TILE_CENTER]                  = { TILE_CENTER,                  "center",                  "Halves",   NULL,                  true, 0.25, 0.0, 0.5, 1.0 },
    [TILE_TOP]                     = { TILE_TOP,                     "top",                     "Halves",   "ctrl+opt+up",         true, 0.0, 0.0, 1.0, 0.5 },
    [TILE_BOTTOM]                  = { TILE_BOTTOM,                  "bottom",                  "Halves",   "ctrl+opt+down",       true, 0.0, 0.5, 1.0, 0.5 },
    /* Corners */
    [TILE_TOP_LEFT]                = { TILE_TOP_LEFT,                "top_left",                "Corners",  "ctrl+opt+u",          true, 0.0, 0.0, 0.5, 0.5 },
    [TILE_TOP_RIGHT]               = { TILE_TOP_RIGHT,               "top_right",               "Corners",  "ctrl+opt+i",          true, 0.5, 0.0, 0.5, 0.5 },
    [TILE_BOTTOM_LEFT]             = { TILE_BOTTOM_LEFT,             "bottom_left",             "Corners",  "ctrl+opt+j",          true, 0.0, 0.5, 0.5, 0.5 },
    [TILE_BOTTOM_RIGHT]            = { TILE_BOTTOM_RIGHT,            "bottom_right",            "Corners",  "ctrl+opt+k",          true, 0.5, 0.5, 0.5, 0.5 },
    /* Thirds */
    [TILE_FIRST_THIRD]             = { TILE_FIRST_THIRD,             "first_third",             "Thirds",   "ctrl+opt+d",          true, 0.0, 0.0, 1.0/3.0, 1.0 },
    [TILE_CENTER_THIRD_V]          = { TILE_CENTER_THIRD_V,          "center_third_v",          "Thirds",   NULL,                  true, 1.0/3.0, 0.0, 1.0/3.0, 1.0 },
    [TILE_LAST_THIRD]              = { TILE_LAST_THIRD,              "last_third",              "Thirds",   NULL,                  true, 2.0/3.0, 0.0, 1.0/3.0, 1.0 },
    [TILE_FIRST_TWO_THIRDS]        = { TILE_FIRST_TWO_THIRDS,        "first_two_thirds",        "Thirds",   NULL,                  true, 0.0, 0.0, 2.0/3.0, 1.0 },
    [TILE_LAST_TWO_THIRDS]         = { TILE_LAST_TWO_THIRDS,         "last_two_thirds",         "Thirds",   NULL,                  true, 1.0/3.0, 0.0, 2.0/3.0, 1.0 },
    [TILE_TOP_THIRD]               = { TILE_TOP_THIRD,               "top_third",               "Thirds",   NULL,                  true, 0.0, 0.0, 1.0, 1.0/3.0 },
    [TILE_CENTER_THIRD]            = { TILE_CENTER_THIRD,            "center_third",            "Thirds",   NULL,                  true, 0.0, 1.0/3.0, 1.0, 1.0/3.0 },
    [TILE_BOTTOM_THIRD]            = { TILE_BOTTOM_THIRD,            "bottom_third",            "Thirds",   NULL,                  true, 0.0, 2.0/3.0, 1.0, 1.0/3.0 },
    [TILE_TOP_TWO_THIRDS]          = { TILE_TOP_TWO_THIRDS,          "top_two_thirds",          "Thirds",   NULL,                  true, 0.0, 0.0, 1.0, 2.0/3.0 },
    [TILE_BOTTOM_TWO_THIRDS]       = { TILE_BOTTOM_TWO_THIRDS,       "bottom_two_thirds",       "Thirds",   NULL,                  true, 0.0, 1.0/3.0, 1.0, 2.0/3.0 },
    [TILE_TOP_LEFT_TWO_THIRDS]     = { TILE_TOP_LEFT_TWO_THIRDS,     "top_left_two_thirds",     "Thirds",   NULL,                  true, 0.0, 0.0, 2.0/3.0, 0.5 },
    [TILE_TOP_RIGHT_TWO_THIRDS]    = { TILE_TOP_RIGHT_TWO_THIRDS,    "top_right_two_thirds",    "Thirds",   NULL,                  true, 1.0/3.0, 0.0, 2.0/3.0, 0.5 },
    [TILE_BOTTOM_LEFT_TWO_THIRDS]  = { TILE_BOTTOM_LEFT_TWO_THIRDS,  "bottom_left_two_thirds",  "Thirds",   NULL,                  true, 0.0, 0.5, 2.0/3.0, 0.5 },
    [TILE_BOTTOM_RIGHT_TWO_THIRDS] = { TILE_BOTTOM_RIGHT_TWO_THIRDS, "bottom_right_two_thirds", "Thirds",   NULL,                  true, 1.0/3.0, 0.5, 2.0/3.0, 0.5 },
    /* Fourths */
    [TILE_FIRST_FOURTH]            = { TILE_FIRST_FOURTH,            "first_fourth",            "Fourths",  NULL,                  true, 0.00, 0.0, 0.25, 1.0 },
    [TILE_SECOND_FOURTH]           = { TILE_SECOND_FOURTH,           "second_fourth",           "Fourths",  NULL,                  true, 0.25, 0.0, 0.25, 1.0 },
    [TILE_THIRD_FOURTH]            = { TILE_THIRD_FOURTH,            "third_fourth",            "Fourths",  NULL,                  true, 0.50, 0.0, 0.25, 1.0 },
    [TILE_LAST_FOURTH]             = { TILE_LAST_FOURTH,             "last_fourth",             "Fourths",  NULL,                  true, 0.75, 0.0, 0.25, 1.0 },
    [TILE_FIRST_THREE_FOURTHS]     = { TILE_FIRST_THREE_FOURTHS,     "first_three_fourths",     "Fourths",  NULL,                  true, 0.00, 0.0, 0.75, 1.0 },
    [TILE_CENTER_THREE_FOURTHS]    = { TILE_CENTER_THREE_FOURTHS,    "center_three_fourths",    "Fourths",  NULL,                  true, 0.125, 0.0, 0.75, 1.0 },
    [TILE_LAST_THREE_FOURTHS]      = { TILE_LAST_THREE_FOURTHS,      "last_three_fourths",      "Fourths",  NULL,                  true, 0.25, 0.0, 0.75, 1.0 },
    /* Fifths */
    [TILE_FIRST_FIFTH]             = { TILE_FIRST_FIFTH,             "first_fifth",             "Fifths",   NULL,                  true, 0.0, 0.0, 0.2, 1.0 },
    [TILE_SECOND_FIFTH]            = { TILE_SECOND_FIFTH,            "second_fifth",            "Fifths",   NULL,                  true, 0.2, 0.0, 0.2, 1.0 },
    [TILE_THIRD_FIFTH]             = { TILE_THIRD_FIFTH,             "third_fifth",             "Fifths",   NULL,                  true, 0.4, 0.0, 0.2, 1.0 },
    [TILE_FOURTH_FIFTH]            = { TILE_FOURTH_FIFTH,            "fourth_fifth",            "Fifths",   NULL,                  true, 0.6, 0.0, 0.2, 1.0 },
    [TILE_LAST_FIFTH]              = { TILE_LAST_FIFTH,              "last_fifth",              "Fifths",   NULL,                  true, 0.8, 0.0, 0.2, 1.0 },
    /* Sixths */
    [TILE_TOP_LEFT_SIXTH]          = { TILE_TOP_LEFT_SIXTH,          "top_left_sixth",          "Sixths",   NULL,                  true, 0.0,     0.0, 1.0/3.0, 0.5 },
    [TILE_TOP_CENTER_SIXTH]        = { TILE_TOP_CENTER_SIXTH,        "top_center_sixth",        "Sixths",   NULL,                  true, 1.0/3.0, 0.0, 1.0/3.0, 0.5 },
    [TILE_TOP_RIGHT_SIXTH]         = { TILE_TOP_RIGHT_SIXTH,         "top_right_sixth",         "Sixths",   NULL,                  true, 2.0/3.0, 0.0, 1.0/3.0, 0.5 },
    [TILE_BOTTOM_LEFT_SIXTH]       = { TILE_BOTTOM_LEFT_SIXTH,       "bottom_left_sixth",       "Sixths",   NULL,                  true, 0.0,     0.5, 1.0/3.0, 0.5 },
    [TILE_BOTTOM_CENTER_SIXTH]     = { TILE_BOTTOM_CENTER_SIXTH,     "bottom_center_sixth",     "Sixths",   NULL,                  true, 1.0/3.0, 0.5, 1.0/3.0, 0.5 },
    [TILE_BOTTOM_RIGHT_SIXTH]      = { TILE_BOTTOM_RIGHT_SIXTH,      "bottom_right_sixth",      "Sixths",   NULL,                  true, 2.0/3.0, 0.5, 1.0/3.0, 0.5 },
    [TILE_FIRST_SIXTH]             = { TILE_FIRST_SIXTH,             "first_sixth",             "Sixths",   NULL,                  true, 0.0,     0.0, 1.0/6.0, 1.0 },
    [TILE_LAST_SIXTH]              = { TILE_LAST_SIXTH,              "last_sixth",              "Sixths",   NULL,                  true, 5.0/6.0, 0.0, 1.0/6.0, 1.0 },
    /* Eighths */
    [TILE_TOP_LEFT_EIGHTH]           = { TILE_TOP_LEFT_EIGHTH,           "top_left_eighth",           "Eighths", NULL, true, 0.00, 0.0, 0.25, 0.5 },
    [TILE_TOP_CENTER_LEFT_EIGHTH]    = { TILE_TOP_CENTER_LEFT_EIGHTH,    "top_center_left_eighth",    "Eighths", NULL, true, 0.25, 0.0, 0.25, 0.5 },
    [TILE_TOP_CENTER_RIGHT_EIGHTH]   = { TILE_TOP_CENTER_RIGHT_EIGHTH,   "top_center_right_eighth",   "Eighths", NULL, true, 0.50, 0.0, 0.25, 0.5 },
    [TILE_TOP_RIGHT_EIGHTH]          = { TILE_TOP_RIGHT_EIGHTH,          "top_right_eighth",          "Eighths", NULL, true, 0.75, 0.0, 0.25, 0.5 },
    [TILE_BOTTOM_LEFT_EIGHTH]        = { TILE_BOTTOM_LEFT_EIGHTH,        "bottom_left_eighth",        "Eighths", NULL, true, 0.00, 0.5, 0.25, 0.5 },
    [TILE_BOTTOM_CENTER_LEFT_EIGHTH] = { TILE_BOTTOM_CENTER_LEFT_EIGHTH, "bottom_center_left_eighth", "Eighths", NULL, true, 0.25, 0.5, 0.25, 0.5 },
    [TILE_BOTTOM_CENTER_RIGHT_EIGHTH]= { TILE_BOTTOM_CENTER_RIGHT_EIGHTH,"bottom_center_right_eighth","Eighths", NULL, true, 0.50, 0.5, 0.25, 0.5 },
    [TILE_BOTTOM_RIGHT_EIGHTH]       = { TILE_BOTTOM_RIGHT_EIGHTH,       "bottom_right_eighth",       "Eighths", NULL, true, 0.75, 0.5, 0.25, 0.5 },
    /* Ninths */
    [TILE_TOP_LEFT_NINTH]          = { TILE_TOP_LEFT_NINTH,          "top_left_ninth",          "Ninths",   NULL, true, 0.0,     0.0,     1.0/3.0, 1.0/3.0 },
    [TILE_TOP_CENTER_NINTH]        = { TILE_TOP_CENTER_NINTH,        "top_center_ninth",        "Ninths",   NULL, true, 1.0/3.0, 0.0,     1.0/3.0, 1.0/3.0 },
    [TILE_TOP_RIGHT_NINTH]         = { TILE_TOP_RIGHT_NINTH,         "top_right_ninth",         "Ninths",   NULL, true, 2.0/3.0, 0.0,     1.0/3.0, 1.0/3.0 },
    [TILE_MIDDLE_LEFT_NINTH]       = { TILE_MIDDLE_LEFT_NINTH,       "middle_left_ninth",       "Ninths",   NULL, true, 0.0,     1.0/3.0, 1.0/3.0, 1.0/3.0 },
    [TILE_MIDDLE_CENTER_NINTH]     = { TILE_MIDDLE_CENTER_NINTH,     "middle_center_ninth",     "Ninths",   NULL, true, 1.0/3.0, 1.0/3.0, 1.0/3.0, 1.0/3.0 },
    [TILE_MIDDLE_RIGHT_NINTH]      = { TILE_MIDDLE_RIGHT_NINTH,      "middle_right_ninth",      "Ninths",   NULL, true, 2.0/3.0, 1.0/3.0, 1.0/3.0, 1.0/3.0 },
    [TILE_BOTTOM_LEFT_NINTH]       = { TILE_BOTTOM_LEFT_NINTH,       "bottom_left_ninth",       "Ninths",   NULL, true, 0.0,     2.0/3.0, 1.0/3.0, 1.0/3.0 },
    [TILE_BOTTOM_CENTER_NINTH]     = { TILE_BOTTOM_CENTER_NINTH,     "bottom_center_ninth",     "Ninths",   NULL, true, 1.0/3.0, 2.0/3.0, 1.0/3.0, 1.0/3.0 },
    [TILE_BOTTOM_RIGHT_NINTH]      = { TILE_BOTTOM_RIGHT_NINTH,      "bottom_right_ninth",      "Ninths",   NULL, true, 2.0/3.0, 2.0/3.0, 1.0/3.0, 1.0/3.0 },
    /* Fill */
    [TILE_FILL_LEFT]               = { TILE_FILL_LEFT,               "fill_left",               "Fill",     NULL, true, 0.0, 0.0, 0.5, 1.0 },
    [TILE_FILL_RIGHT]              = { TILE_FILL_RIGHT,              "fill_right",              "Fill",     NULL, true, 0.5, 0.0, 0.5, 1.0 },
    [TILE_FILL_TOP_LEFT]           = { TILE_FILL_TOP_LEFT,           "fill_top_left",           "Fill",     NULL, true, 0.0, 0.0, 0.5, 0.5 },
    [TILE_FILL_TOP_RIGHT]          = { TILE_FILL_TOP_RIGHT,          "fill_top_right",          "Fill",     NULL, true, 0.5, 0.0, 0.5, 0.5 },
    [TILE_FILL_BOTTOM_LEFT]        = { TILE_FILL_BOTTOM_LEFT,        "fill_bottom_left",        "Fill",     NULL, true, 0.0, 0.5, 0.5, 0.5 },
    [TILE_FILL_BOTTOM_RIGHT]       = { TILE_FILL_BOTTOM_RIGHT,       "fill_bottom_right",       "Fill",     NULL, true, 0.5, 0.5, 0.5, 0.5 },
    /* Display & Space */
    [TILE_NEXT_DISPLAY]            = { TILE_NEXT_DISPLAY,            "next_display",            "Display",  NULL,                 false, 0,0,0,0 },
    [TILE_PREV_DISPLAY]            = { TILE_PREV_DISPLAY,            "prev_display",            "Display",  NULL,                 false, 0,0,0,0 },
    [TILE_NEXT_DISPLAY_CENTERED]   = { TILE_NEXT_DISPLAY_CENTERED,   "next_display_centered",   "Display",  "ctrl+opt+cmd+right", false, 0,0,0,0 },
    [TILE_PREV_DISPLAY_CENTERED]   = { TILE_PREV_DISPLAY_CENTERED,   "prev_display_centered",   "Display",  "ctrl+opt+cmd+left",  false, 0,0,0,0 },
    [TILE_NEXT_SPACE]              = { TILE_NEXT_SPACE,              "next_space",              "Display",  NULL,                 false, 0,0,0,0 },
    [TILE_PREV_SPACE]              = { TILE_PREV_SPACE,              "prev_space",              "Display",  NULL,                 false, 0,0,0,0 },
    /* Snap */
    [TILE_SNAP_LEFT]               = { TILE_SNAP_LEFT,               "snap_left",               "Snap",     NULL, false, 0,0,0,0 },
    [TILE_SNAP_RIGHT]              = { TILE_SNAP_RIGHT,              "snap_right",              "Snap",     NULL, false, 0,0,0,0 },
    [TILE_SNAP_UP]                 = { TILE_SNAP_UP,                 "snap_up",                 "Snap",     NULL, false, 0,0,0,0 },
    [TILE_SNAP_DOWN]               = { TILE_SNAP_DOWN,               "snap_down",               "Snap",     NULL, false, 0,0,0,0 },
    [TILE_SNAP_TOP_LEFT]           = { TILE_SNAP_TOP_LEFT,           "snap_top_left",           "Snap",     NULL, false, 0,0,0,0 },
    [TILE_SNAP_TOP_RIGHT]          = { TILE_SNAP_TOP_RIGHT,          "snap_top_right",          "Snap",     NULL, false, 0,0,0,0 },
    [TILE_SNAP_BOTTOM_LEFT]        = { TILE_SNAP_BOTTOM_LEFT,        "snap_bottom_left",        "Snap",     NULL, false, 0,0,0,0 },
    [TILE_SNAP_BOTTOM_RIGHT]       = { TILE_SNAP_BOTTOM_RIGHT,       "snap_bottom_right",       "Snap",     NULL, false, 0,0,0,0 },
    /* Size */
    [TILE_LARGER]                  = { TILE_LARGER,                  "larger",                  "Size",     "ctrl+opt+=", false, 0,0,0,0 },
    [TILE_SMALLER]                 = { TILE_SMALLER,                 "smaller",                 "Size",     "ctrl+opt+-", false, 0,0,0,0 },
    [TILE_LARGER_WIDTH]            = { TILE_LARGER_WIDTH,            "larger_width",            "Size",     NULL,         false, 0,0,0,0 },
    [TILE_SMALLER_WIDTH]           = { TILE_SMALLER_WIDTH,           "smaller_width",           "Size",     NULL,         false, 0,0,0,0 },
    [TILE_LARGER_HEIGHT]           = { TILE_LARGER_HEIGHT,           "larger_height",           "Size",     NULL,         false, 0,0,0,0 },
    [TILE_SMALLER_HEIGHT]          = { TILE_SMALLER_HEIGHT,          "smaller_height",          "Size",     NULL,         false, 0,0,0,0 },
    /* Other */
    [TILE_MOVE_TO_CENTER]          = { TILE_MOVE_TO_CENTER,          "move_to_center",          "Other",    "ctrl+opt+c",      false, 0,0,0,0 },
    [TILE_UPPER_CENTER]            = { TILE_UPPER_CENTER,            "upper_center",            "Other",    NULL,              false, 0,0,0,0 },
    [TILE_REASONABLE_SIZE]         = { TILE_REASONABLE_SIZE,         "reasonable_size",         "Other",    NULL,              true,  0.15, 0.10, 0.70, 0.80 },
    [TILE_RESTORE]                 = { TILE_RESTORE,                 "restore",                 "Other",    "ctrl+opt+delete", false, 0,0,0,0 },
    [TILE_LAST]                    = { TILE_LAST,                    "last",                    "Other",    NULL,              false, 0,0,0,0 },
    /* Multiple Windows */
    [TILE_REVEAL_DESKTOP_EDGE]     = { TILE_REVEAL_DESKTOP_EDGE,     "reveal_desktop_edge",     "Multi",    NULL, true,  0.0, 0.0, 0.90, 1.0 },
    [TILE_LEFT_AND_RIGHT]          = { TILE_LEFT_AND_RIGHT,          "left_and_right",          "Multi",    NULL, false, 0,0,0,0 },
    [TILE_TOP_AND_BOTTOM]          = { TILE_TOP_AND_BOTTOM,          "top_and_bottom",          "Multi",    NULL, false, 0,0,0,0 },
    [TILE_LEFT_AND_QUARTERS]       = { TILE_LEFT_AND_QUARTERS,       "left_and_quarters",       "Multi",    NULL, false, 0,0,0,0 },
    [TILE_RIGHT_AND_QUARTERS]      = { TILE_RIGHT_AND_QUARTERS,      "right_and_quarters",      "Multi",    NULL, false, 0,0,0,0 },
    [TILE_CORNER_TILES]            = { TILE_CORNER_TILES,            "corner_tiles",            "Multi",    NULL, false, 0,0,0,0 },
    [TILE_THIRDS_TILES]            = { TILE_THIRDS_TILES,            "thirds_tiles",            "Multi",    NULL, false, 0,0,0,0 },
    [TILE_FOURTHS_TILES]           = { TILE_FOURTHS_TILES,           "fourths_tiles",           "Multi",    NULL, false, 0,0,0,0 },
    [TILE_SIXTHS_TILES]            = { TILE_SIXTHS_TILES,            "sixths_tiles",            "Multi",    NULL, false, 0,0,0,0 },
    [TILE_CASCADE_ALL]             = { TILE_CASCADE_ALL,             "cascade_all",             "Multi",    NULL, false, 0,0,0,0 },
    [TILE_CASCADE_APP]             = { TILE_CASCADE_APP,             "cascade_app",             "Multi",    NULL, false, 0,0,0,0 },
    [TILE_APP_NEXT_DISPLAY]        = { TILE_APP_NEXT_DISPLAY,        "app_next_display",        "Multi",    NULL, false, 0,0,0,0 },
    [TILE_APP_PREV_DISPLAY]        = { TILE_APP_PREV_DISPLAY,        "app_prev_display",        "Multi",    NULL, false, 0,0,0,0 },
};

/* ── Keycode table for shortcut parsing/formatting ──────────────────────── */
typedef struct {
    const char *name;
    CGKeyCode code;
} key_name_t;

static const key_name_t k_keys[] = {
    { "return", 0x24 }, { "enter",  0x24 }, { "delete", 0x33 }, { "backspace", 0x33 },
    { "space",  0x31 }, { "tab",    0x30 }, { "esc",    0x35 },
    { "left",   0x7B }, { "right",  0x7C }, { "down",   0x7D }, { "up",        0x7E },
    { "=",      0x18 }, { "equal",  0x18 }, { "+",      0x18 },
    { "-",      0x1B }, { "minus",  0x1B },
    { "a", 0x00 }, { "s", 0x01 }, { "d", 0x02 }, { "f", 0x03 }, { "h", 0x04 },
    { "g", 0x05 }, { "z", 0x06 }, { "x", 0x07 }, { "c", 0x08 }, { "v", 0x09 },
    { "b", 0x0B }, { "q", 0x0C }, { "w", 0x0D }, { "e", 0x0E }, { "r", 0x0F },
    { "y", 0x10 }, { "t", 0x11 }, { "1", 0x12 }, { "2", 0x13 }, { "3", 0x14 },
    { "4", 0x15 }, { "6", 0x16 }, { "5", 0x17 }, { "9", 0x19 }, { "7", 0x1A },
    { "8", 0x1C }, { "0", 0x1D }, { "]", 0x1E }, { "o", 0x1F }, { "u", 0x20 },
    { "[", 0x21 }, { "i", 0x22 }, { "p", 0x23 }, { "l", 0x25 }, { "j", 0x26 },
    { "k", 0x28 }, { "n", 0x2D }, { "m", 0x2E },
};

bool tile_parse_shortcut(const char *str, tile_shortcut_t *out) {
    memset(out, 0, sizeof(*out));
    if (!str || !*str || strcasecmp(str, "none") == 0) return true;

    char buf[128];
    snprintf(buf, sizeof(buf), "%s", str);
    uint32_t mods = 0;
    bool has_key = false;
    CGKeyCode key = 0;

    char *p = buf;
    while (*p) {
        char *plus = strchr(p, '+');
        if (plus) *plus = '\0';
        if (strcasecmp(p, "ctrl") == 0 || strcasecmp(p, "control") == 0) mods |= TILE_MOD_CTRL;
        else if (strcasecmp(p, "opt") == 0 || strcasecmp(p, "alt") == 0 || strcasecmp(p, "option") == 0) mods |= TILE_MOD_OPT;
        else if (strcasecmp(p, "shift") == 0) mods |= TILE_MOD_SHIFT;
        else if (strcasecmp(p, "cmd") == 0 || strcasecmp(p, "command") == 0) mods |= TILE_MOD_CMD;
        else {
            for (size_t i = 0; i < sizeof(k_keys) / sizeof(k_keys[0]); i++) {
                if (strcasecmp(p, k_keys[i].name) == 0) {
                    key = k_keys[i].code;
                    has_key = true;
                    break;
                }
            }
        }
        if (!plus) break;
        p = plus + 1;
    }

    if (!has_key) return false;
    out->enabled = true;
    out->keycode = key;
    out->mods = mods;
    return true;
}

void tile_format_shortcut(const tile_shortcut_t *sc, char *buf, size_t cap) {
    if (!sc || !sc->enabled) {
        snprintf(buf, cap, "none");
        return;
    }
    const char *kname = "?";
    for (size_t i = 0; i < sizeof(k_keys) / sizeof(k_keys[0]); i++) {
        if (k_keys[i].code == sc->keycode) {
            kname = k_keys[i].name;
            break;
        }
    }
    snprintf(buf, cap, "%s%s%s%s%s",
             (sc->mods & TILE_MOD_CTRL)  ? "ctrl+"  : "",
             (sc->mods & TILE_MOD_OPT)   ? "opt+"   : "",
             (sc->mods & TILE_MOD_SHIFT) ? "shift+" : "",
             (sc->mods & TILE_MOD_CMD)   ? "cmd+"   : "",
             kname);
}

tile_action_t tile_parse_action(const char *name) {
    if (!name || !*name) return TILE_NONE;
    for (int i = 1; i < TILE_COUNT; i++) {
        if (k_specs[i].name && strcasecmp(name, k_specs[i].name) == 0) {
            return (tile_action_t)i;
        }
    }
    return TILE_NONE;
}

const tile_meta_t *tile_get_meta(tile_action_t action) {
    static tile_meta_t meta;
    if (action < 0 || action >= TILE_COUNT) return NULL;
    meta.action = action;
    meta.name = k_specs[action].name;
    meta.category = k_specs[action].category;
    meta.default_shortcut = k_specs[action].default_sc;
    return &meta;
}

void tile_init_default_shortcuts(tile_shortcut_t shortcuts[TILE_COUNT]) {
    memset(shortcuts, 0, sizeof(tile_shortcut_t) * TILE_COUNT);
    for (int i = 1; i < TILE_COUNT; i++) {
        if (k_specs[i].default_sc) {
            tile_parse_shortcut(k_specs[i].default_sc, &shortcuts[i]);
        }
    }
}

tile_action_t tile_match_keydown(CGKeyCode keycode, CGEventFlags flags,
                                 const tile_shortcut_t shortcuts[TILE_COUNT]) {
    uint32_t mods = 0;
    if (flags & kCGEventFlagMaskControl)   mods |= TILE_MOD_CTRL;
    if (flags & kCGEventFlagMaskAlternate) mods |= TILE_MOD_OPT;
    if (flags & kCGEventFlagMaskShift)     mods |= TILE_MOD_SHIFT;
    if (flags & kCGEventFlagMaskCommand)   mods |= TILE_MOD_CMD;
    if (mods == 0) return TILE_NONE;

    for (int i = 1; i < TILE_COUNT; i++) {
        if (shortcuts[i].enabled &&
            shortcuts[i].keycode == keycode &&
            shortcuts[i].mods == mods) {
            return (tile_action_t)i;
        }
    }
    return TILE_NONE;
}

/* ── AXUIElement helpers (with EnhancedUserInterface workaround) ────────── */
typedef struct {
    pid_t pid;
    CGRect prev_frame;
    CGRect orig_frame;
    bool valid;
} win_history_t;

#define HISTORY_CAP 16
static win_history_t g_hist[HISTORY_CAP];

static void hist_save(pid_t pid, CGRect frame) {
    for (int i = 0; i < HISTORY_CAP; i++) {
        if (g_hist[i].valid && g_hist[i].pid == pid) {
            g_hist[i].prev_frame = frame;
            return;
        }
    }
    for (int i = 0; i < HISTORY_CAP; i++) {
        if (!g_hist[i].valid) {
            g_hist[i].pid = pid;
            g_hist[i].prev_frame = frame;
            g_hist[i].orig_frame = frame;
            g_hist[i].valid = true;
            return;
        }
    }
    g_hist[0].pid = pid;
    g_hist[0].prev_frame = frame;
    g_hist[0].orig_frame = frame;
    g_hist[0].valid = true;
}

static bool hist_get(pid_t pid, bool orig, CGRect *out) {
    for (int i = 0; i < HISTORY_CAP; i++) {
        if (g_hist[i].valid && g_hist[i].pid == pid) {
            *out = orig ? g_hist[i].orig_frame : g_hist[i].prev_frame;
            return true;
        }
    }
    return false;
}

static bool ax_get_frame(AXUIElementRef win, CGRect *out) {
    CFTypeRef pos_ref = NULL, size_ref = NULL;
    if (AXUIElementCopyAttributeValue(win, kAXPositionAttribute, &pos_ref) != kAXErrorSuccess || !pos_ref) {
        return false;
    }
    if (AXUIElementCopyAttributeValue(win, kAXSizeAttribute, &size_ref) != kAXErrorSuccess || !size_ref) {
        CFRelease(pos_ref);
        return false;
    }
    CGPoint pt = {0, 0};
    CGSize sz = {0, 0};
    bool ok = AXValueGetValue((AXValueRef)pos_ref, kAXValueCGPointType, &pt) &&
              AXValueGetValue((AXValueRef)size_ref, kAXValueCGSizeType, &sz);
    CFRelease(pos_ref);
    CFRelease(size_ref);
    if (ok) *out = CGRectMake(pt.x, pt.y, sz.width, sz.height);
    return ok;
}

static void ax_set_frame(AXUIElementRef app, AXUIElementRef win, CGRect target, CGRect screen) {
    /* Temporarily disable AXEnhancedUserInterface (Electron/Chrome animation fix) */
    bool restored_eui = false;
    CFTypeRef eui_ref = NULL;
    if (app && AXUIElementCopyAttributeValue(app, CFSTR("AXEnhancedUserInterface"), &eui_ref) == kAXErrorSuccess && eui_ref) {
        if (CFGetTypeID(eui_ref) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)eui_ref)) {
            AXUIElementSetAttributeValue(app, CFSTR("AXEnhancedUserInterface"), kCFBooleanFalse);
            restored_eui = true;
        }
        CFRelease(eui_ref);
    }

    CGPoint pt = target.origin;
    CGSize sz = target.size;
    AXValueRef pos_val = AXValueCreate(kAXValueCGPointType, &pt);
    AXValueRef sz_val  = AXValueCreate(kAXValueCGSizeType, &sz);

    /* Pass 1: Position first (moves window onto target display), then Size */
    if (pos_val) AXUIElementSetAttributeValue(win, kAXPositionAttribute, pos_val);
    if (sz_val)  AXUIElementSetAttributeValue(win, kAXSizeAttribute, sz_val);

    /* Cross-display DPI/bounds fix: if height/width/pos got clamped to old display, re-apply */
    CGRect check;
    if (ax_get_frame(win, &check) &&
        (fabs(check.origin.x - pt.x) > 4.0 || fabs(check.origin.y - pt.y) > 4.0 ||
         fabs(check.size.width - sz.width) > 4.0 || fabs(check.size.height - sz.height) > 4.0)) {
        usleep(15000);
        if (pos_val) AXUIElementSetAttributeValue(win, kAXPositionAttribute, pos_val);
        if (sz_val)  AXUIElementSetAttributeValue(win, kAXSizeAttribute, sz_val);
    }

    if (pos_val) CFRelease(pos_val);
    if (sz_val)  CFRelease(sz_val);

    /* BestEffortWindowMover: if app clamped min size and overflowed screen, pull back inside */
    CGRect actual;
    if (!CGRectIsEmpty(screen) && ax_get_frame(win, &actual)) {
        CGPoint fixed = actual.origin;
        bool moved = false;
        if (actual.origin.x + actual.size.width > screen.origin.x + screen.size.width) {
            fixed.x = screen.origin.x + screen.size.width - actual.size.width;
            if (fixed.x < screen.origin.x) fixed.x = screen.origin.x;
            moved = true;
        }
        if (actual.origin.y + actual.size.height > screen.origin.y + screen.size.height) {
            fixed.y = screen.origin.y + screen.size.height - actual.size.height;
            if (fixed.y < screen.origin.y) fixed.y = screen.origin.y;
            moved = true;
        }
        if (moved) {
            AXValueRef fp = AXValueCreate(kAXValueCGPointType, &fixed);
            if (fp) {
                AXUIElementSetAttributeValue(win, kAXPositionAttribute, fp);
                CFRelease(fp);
            }
        }
    }

    if (restored_eui && app) {
        AXUIElementSetAttributeValue(app, CFSTR("AXEnhancedUserInterface"), kCFBooleanTrue);
    }
}

static pid_t frontmost_window_pid(void) {
    CFArrayRef list = CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
        kCGNullWindowID);
    if (!list) return 0;

    pid_t found = 0;
    CFIndex n = CFArrayGetCount(list);
    for (CFIndex i = 0; i < n; i++) {
        CFDictionaryRef dict = (CFDictionaryRef)CFArrayGetValueAtIndex(list, i);
        CFNumberRef layer_num = CFDictionaryGetValue(dict, kCGWindowLayer);
        int32_t layer = -1;
        if (layer_num) CFNumberGetValue(layer_num, kCFNumberSInt32Type, &layer);
        if (layer != 0) continue;

        CFNumberRef pid_num = CFDictionaryGetValue(dict, kCGWindowOwnerPID);
        int32_t pid = 0;
        if (pid_num) CFNumberGetValue(pid_num, kCFNumberSInt32Type, &pid);
        if (pid > 0) {
            found = (pid_t)pid;
            break;
        }
    }
    CFRelease(list);
    return found;
}

static bool get_focused_window(AXUIElementRef *out_app, AXUIElementRef *out_win, pid_t *out_pid) {
    if (!AXIsProcessTrusted()) {
        fprintf(stderr, "warn: [tile] Accessibility permission not granted (AXIsProcessTrusted=false).\n");
        return false;
    }

    AXUIElementRef app = NULL;
    AXUIElementRef sys = AXUIElementCreateSystemWide();
    if (sys) {
        AXUIElementSetMessagingTimeout(sys, 0.5f);
        CFTypeRef app_ref = NULL;
        if (AXUIElementCopyAttributeValue(sys, kAXFocusedApplicationAttribute, &app_ref) == kAXErrorSuccess && app_ref) {
            app = (AXUIElementRef)app_ref;
        }
        CFRelease(sys);
    }

    /* Fallback for CLI/launchd daemons where kAXFocusedApplicationAttribute returns -25204 */
    if (!app) {
        pid_t fpid = frontmost_window_pid();
        if (fpid > 0) {
            app = AXUIElementCreateApplication(fpid);
        }
    }
    if (!app) return false;
    AXUIElementSetMessagingTimeout(app, 0.5f);

    CFTypeRef win_ref = NULL;
    AXError err = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute, &win_ref);
    if ((err != kAXErrorSuccess || !win_ref)) {
        /* Fallback to first window in kAXWindowsAttribute */
        CFTypeRef wins_ref = NULL;
        if (AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &wins_ref) == kAXErrorSuccess && wins_ref) {
            CFArrayRef wins = (CFArrayRef)wins_ref;
            if (CFArrayGetCount(wins) > 0) {
                win_ref = CFRetain(CFArrayGetValueAtIndex(wins, 0));
                err = kAXErrorSuccess;
            }
            CFRelease(wins_ref);
        }
    }
    if (err != kAXErrorSuccess || !win_ref) {
        fprintf(stderr, "warn: [tile] kAXFocusedWindowAttribute failed: %d\n", (int)err);
        CFRelease(app);
        return false;
    }

    AXUIElementRef win = (AXUIElementRef)win_ref;
    AXUIElementSetMessagingTimeout(win, 0.5f);

    pid_t pid = 0;
    AXUIElementGetPid(app, &pid);
    *out_app = app;
    *out_win = win;
    if (out_pid) *out_pid = pid;
    return true;
}

static CGRect display_usable_rect(CGDirectDisplayID disp) {
    CGRect b = CGDisplayBounds(disp);
    /* Reserve macOS menu bar (~25pt on primary display) */
    if (disp == CGMainDisplayID()) {
        b.origin.y += 25.0;
        b.size.height -= 25.0;
    }
    return b;
}

static uint32_t get_displays(CGDirectDisplayID *list, uint32_t cap) {
    uint32_t count = 0;
    if (CGGetActiveDisplayList(cap, list, &count) != kCGErrorSuccess) return 0;
    /* Sort left-to-right (tie-break top-to-bottom) for spatial next/prev display */
    for (uint32_t i = 1; i < count; i++) {
        CGDirectDisplayID key = list[i];
        CGRect kb = CGDisplayBounds(key);
        int j = (int)i - 1;
        while (j >= 0) {
            CGRect jb = CGDisplayBounds(list[j]);
            if (jb.origin.x < kb.origin.x ||
                (jb.origin.x == kb.origin.x && jb.origin.y <= kb.origin.y)) {
                break;
            }
            list[j + 1] = list[j];
            j--;
        }
        list[j + 1] = key;
    }
    return count;
}

static uint32_t find_display_for_rect(CGRect r, const CGDirectDisplayID *list, uint32_t count) {
    CGPoint center = CGPointMake(r.origin.x + r.size.width * 0.5, r.origin.y + r.size.height * 0.5);
    for (uint32_t i = 0; i < count; i++) {
        if (CGRectContainsPoint(CGDisplayBounds(list[i]), center)) return i;
    }
    return 0;
}

static CGRect grid_rect(CGRect scr, double fx, double fy, double fw, double fh, int gap) {
    double g = gap > 0 ? (double)gap : 0.0;
    double x = scr.origin.x + scr.size.width * fx + g;
    double y = scr.origin.y + scr.size.height * fy + g;
    double w = scr.size.width * fw - 2.0 * g;
    double h = scr.size.height * fh - 2.0 * g;
    if (w < 100.0) w = 100.0;
    if (h < 100.0) h = 100.0;
    return CGRectMake(floor(x), floor(y), floor(w), floor(h));
}

static void tile_app_windows(AXUIElementRef app, CGRect scr, const double rects[][4], size_t nrects, int gap) {
    CFTypeRef wins_ref = NULL;
    if (AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &wins_ref) != kAXErrorSuccess || !wins_ref) return;
    CFArrayRef wins = (CFArrayRef)wins_ref;
    CFIndex total = CFArrayGetCount(wins);
    for (CFIndex i = 0; i < total && (size_t)i < nrects; i++) {
        AXUIElementRef w = (AXUIElementRef)CFArrayGetValueAtIndex(wins, i);
        CGRect target = grid_rect(scr, rects[i][0], rects[i][1], rects[i][2], rects[i][3], gap);
        ax_set_frame(app, w, target, scr);
    }
    CFRelease(wins_ref);
}

static bool rect_horiz_eq(CGRect a, CGRect b, double tol) {
    return fabs(a.origin.x - b.origin.x) <= tol &&
           fabs(a.size.width - b.size.width) <= tol;
}

bool tile_execute(tile_action_t action, int gap_px) {
    if (action <= TILE_NONE || action >= TILE_COUNT) return false;

    if (action == TILE_NEXT_SPACE) { inject_action(ACTION_SPACE_RIGHT); return true; }
    if (action == TILE_PREV_SPACE) { inject_action(ACTION_SPACE_LEFT);  return true; }

    AXUIElementRef app = NULL, win = NULL;
    pid_t pid = 0;
    if (!get_focused_window(&app, &win, &pid)) return false;

    CGRect cur = CGRectZero;
    if (!ax_get_frame(win, &cur)) {
        CFRelease(win);
        CFRelease(app);
        return false;
    }

    CGDirectDisplayID disps[8];
    uint32_t dcount = get_displays(disps, 8);
    if (dcount == 0) {
        CFRelease(win);
        CFRelease(app);
        return false;
    }
    uint32_t di = find_display_for_rect(cur, disps, dcount);
    CGRect scr = display_usable_rect(disps[di]);

    if (action != TILE_RESTORE && action != TILE_LAST) {
        hist_save(pid, cur);
    }

    const tile_spec_t *sp = &k_specs[action];
    if (sp->is_grid) {
        CGRect target = grid_rect(scr, sp->fx, sp->fy, sp->fw, sp->fh, gap_px);
        if (dcount > 1 && (action == TILE_RIGHT || action == TILE_LEFT) &&
            rect_horiz_eq(cur, target, 24.0)) {
            uint32_t next_i = (action == TILE_RIGHT)
                                  ? (di + 1) % dcount
                                  : (di + dcount - 1) % dcount;
            scr = display_usable_rect(disps[next_i]);
            const tile_spec_t *opp = &k_specs[action == TILE_RIGHT ? TILE_LEFT : TILE_RIGHT];
            target = grid_rect(scr, opp->fx, opp->fy, opp->fw, opp->fh, gap_px);
        }
        ax_set_frame(app, win, target, scr);
        CFRelease(win);
        CFRelease(app);
        return true;
    }

    CGRect target = cur;
    double step = 40.0;

    switch (action) {
        case TILE_MAXIMIZE_HEIGHT:
            target.origin.y = scr.origin.y + gap_px;
            target.size.height = scr.size.height - 2.0 * gap_px;
            break;
        case TILE_NEXT_DISPLAY:
        case TILE_PREV_DISPLAY:
        case TILE_NEXT_DISPLAY_CENTERED:
        case TILE_PREV_DISPLAY_CENTERED: {
            if (dcount > 1) {
                uint32_t next_i = (action == TILE_NEXT_DISPLAY || action == TILE_NEXT_DISPLAY_CENTERED)
                                      ? (di + 1) % dcount
                                      : (di + dcount - 1) % dcount;
                scr = display_usable_rect(disps[next_i]);
                if (action == TILE_NEXT_DISPLAY_CENTERED || action == TILE_PREV_DISPLAY_CENTERED) {
                    target.origin.x = scr.origin.x + (scr.size.width - cur.size.width) * 0.5;
                    target.origin.y = scr.origin.y + (scr.size.height - cur.size.height) * 0.5;
                } else {
                    target.origin.x = scr.origin.x + (cur.origin.x - display_usable_rect(disps[di]).origin.x);
                    target.origin.y = scr.origin.y + (cur.origin.y - display_usable_rect(disps[di]).origin.y);
                }
            }
            break;
        }
        case TILE_SNAP_LEFT:         target.origin.x = scr.origin.x + gap_px; break;
        case TILE_SNAP_RIGHT:        target.origin.x = scr.origin.x + scr.size.width - cur.size.width - gap_px; break;
        case TILE_SNAP_UP:           target.origin.y = scr.origin.y + gap_px; break;
        case TILE_SNAP_DOWN:         target.origin.y = scr.origin.y + scr.size.height - cur.size.height - gap_px; break;
        case TILE_SNAP_TOP_LEFT:     target.origin.x = scr.origin.x + gap_px; target.origin.y = scr.origin.y + gap_px; break;
        case TILE_SNAP_TOP_RIGHT:    target.origin.x = scr.origin.x + scr.size.width - cur.size.width - gap_px; target.origin.y = scr.origin.y + gap_px; break;
        case TILE_SNAP_BOTTOM_LEFT:  target.origin.x = scr.origin.x + gap_px; target.origin.y = scr.origin.y + scr.size.height - cur.size.height - gap_px; break;
        case TILE_SNAP_BOTTOM_RIGHT: target.origin.x = scr.origin.x + scr.size.width - cur.size.width - gap_px; target.origin.y = scr.origin.y + scr.size.height - cur.size.height - gap_px; break;
        case TILE_LARGER:            target = CGRectInset(cur, -step, -step); break;
        case TILE_SMALLER:           target = CGRectInset(cur, step, step); break;
        case TILE_LARGER_WIDTH:      target = CGRectInset(cur, -step, 0); break;
        case TILE_SMALLER_WIDTH:     target = CGRectInset(cur, step, 0); break;
        case TILE_LARGER_HEIGHT:     target = CGRectInset(cur, 0, -step); break;
        case TILE_SMALLER_HEIGHT:    target = CGRectInset(cur, 0, step); break;
        case TILE_MOVE_TO_CENTER:
            target.origin.x = scr.origin.x + (scr.size.width - cur.size.width) * 0.5;
            target.origin.y = scr.origin.y + (scr.size.height - cur.size.height) * 0.5;
            break;
        case TILE_UPPER_CENTER:
            target.origin.x = scr.origin.x + (scr.size.width - cur.size.width) * 0.5;
            target.origin.y = scr.origin.y + gap_px;
            break;
        case TILE_RESTORE:
            hist_get(pid, true, &target);
            break;
        case TILE_LAST:
            hist_get(pid, false, &target);
            break;
        case TILE_LEFT_AND_RIGHT: {
            static const double r[2][4] = { {0,0,0.5,1}, {0.5,0,0.5,1} };
            tile_app_windows(app, scr, r, 2, gap_px);
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_TOP_AND_BOTTOM: {
            static const double r[2][4] = { {0,0,1,0.5}, {0,0.5,1,0.5} };
            tile_app_windows(app, scr, r, 2, gap_px);
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_LEFT_AND_QUARTERS: {
            static const double r[3][4] = { {0,0,0.5,1}, {0.5,0,0.5,0.5}, {0.5,0.5,0.5,0.5} };
            tile_app_windows(app, scr, r, 3, gap_px);
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_RIGHT_AND_QUARTERS: {
            static const double r[3][4] = { {0.5,0,0.5,1}, {0,0,0.5,0.5}, {0,0.5,0.5,0.5} };
            tile_app_windows(app, scr, r, 3, gap_px);
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_CORNER_TILES: {
            static const double r[4][4] = { {0,0,0.5,0.5}, {0.5,0,0.5,0.5}, {0,0.5,0.5,0.5}, {0.5,0.5,0.5,0.5} };
            tile_app_windows(app, scr, r, 4, gap_px);
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_THIRDS_TILES: {
            static const double r[3][4] = { {0,0,1.0/3,1}, {1.0/3,0,1.0/3,1}, {2.0/3,0,1.0/3,1} };
            tile_app_windows(app, scr, r, 3, gap_px);
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_FOURTHS_TILES: {
            static const double r[4][4] = { {0,0,0.25,1}, {0.25,0,0.25,1}, {0.5,0,0.25,1}, {0.75,0,0.25,1} };
            tile_app_windows(app, scr, r, 4, gap_px);
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_SIXTHS_TILES: {
            static const double r[6][4] = {
                {0,0,1.0/3,0.5}, {1.0/3,0,1.0/3,0.5}, {2.0/3,0,1.0/3,0.5},
                {0,0.5,1.0/3,0.5}, {1.0/3,0.5,1.0/3,0.5}, {2.0/3,0.5,1.0/3,0.5}
            };
            tile_app_windows(app, scr, r, 6, gap_px);
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_CASCADE_ALL:
        case TILE_CASCADE_APP: {
            CFTypeRef wins_ref = NULL;
            if (AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &wins_ref) == kAXErrorSuccess && wins_ref) {
                CFArrayRef wins = (CFArrayRef)wins_ref;
                CFIndex total = CFArrayGetCount(wins);
                for (CFIndex i = 0; i < total; i++) {
                    AXUIElementRef w = (AXUIElementRef)CFArrayGetValueAtIndex(wins, i);
                    CGRect t = CGRectMake(scr.origin.x + 30.0 + i * 28.0,
                                          scr.origin.y + 30.0 + i * 28.0,
                                          scr.size.width * 0.65, scr.size.height * 0.70);
                    ax_set_frame(app, w, t, scr);
                }
                CFRelease(wins_ref);
            }
            CFRelease(win); CFRelease(app); return true;
        }
        case TILE_APP_NEXT_DISPLAY:
        case TILE_APP_PREV_DISPLAY: {
            if (dcount > 1) {
                uint32_t next_i = (action == TILE_APP_NEXT_DISPLAY) ? (di + 1) % dcount : (di + dcount - 1) % dcount;
                CGRect dst = display_usable_rect(disps[next_i]);
                CFTypeRef wins_ref = NULL;
                if (AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &wins_ref) == kAXErrorSuccess && wins_ref) {
                    CFArrayRef wins = (CFArrayRef)wins_ref;
                    CFIndex total = CFArrayGetCount(wins);
                    for (CFIndex i = 0; i < total; i++) {
                        AXUIElementRef w = (AXUIElementRef)CFArrayGetValueAtIndex(wins, i);
                        CGRect wf;
                        if (ax_get_frame(w, &wf)) {
                            wf.origin.x = dst.origin.x + (dst.size.width - wf.size.width) * 0.5;
                            wf.origin.y = dst.origin.y + (dst.size.height - wf.size.height) * 0.5;
                            ax_set_frame(app, w, wf, dst);
                        }
                    }
                    CFRelease(wins_ref);
                }
            }
            CFRelease(win); CFRelease(app); return true;
        }
        default:
            break;
    }

    if (target.size.width < 120.0) target.size.width = 120.0;
    if (target.size.height < 100.0) target.size.height = 100.0;
    ax_set_frame(app, win, target, scr);
    CFRelease(win);
    CFRelease(app);
    return true;
}

/* ── Drag-to-Edge Snap Areas ────────────────────────────────────────────── */
static bool g_snap_tracking = false;
static bool g_snap_is_window_drag = false;
static CGPoint g_snap_down_pt = {0, 0};
static CGPoint g_snap_win_start_origin = {0, 0};
static bool g_snap_have_win_origin = false;

void tile_snap_on_mouse_down(CGPoint pt) {
    g_snap_tracking = true;
    g_snap_is_window_drag = false;
    g_snap_down_pt = pt;
    g_snap_have_win_origin = false;

    AXUIElementRef app = NULL, win = NULL;
    if (get_focused_window(&app, &win, NULL)) {
        CGRect f;
        if (ax_get_frame(win, &f)) {
            g_snap_win_start_origin = f.origin;
            g_snap_have_win_origin = true;
        }
        CFRelease(win);
        CFRelease(app);
    }
}

static tile_action_t snap_action_for_point(CGPoint pt, CGRect *out_usable) {
    CGDirectDisplayID disps[8];
    uint32_t dcount = get_displays(disps, 8);
    if (dcount == 0) return TILE_NONE;

    CGDirectDisplayID hit = disps[0];
    CGRect b = CGDisplayBounds(hit);
    for (uint32_t i = 0; i < dcount; i++) {
        CGRect db = CGDisplayBounds(disps[i]);
        if (CGRectContainsPoint(db, pt)) {
            hit = disps[i];
            b = db;
            break;
        }
    }
    if (out_usable) *out_usable = display_usable_rect(hit);

    const double edge = 14.0;
    const double corner = 48.0;
    double left_d   = pt.x - b.origin.x;
    double right_d  = (b.origin.x + b.size.width) - pt.x;
    double top_d    = pt.y - b.origin.y;
    double bottom_d = (b.origin.y + b.size.height) - pt.y;

    bool near_l = left_d <= edge;
    bool near_r = right_d <= edge;
    bool near_t = top_d <= edge + 25.0; /* account for menu bar */
    bool near_b = bottom_d <= edge;

    if ((near_l && top_d <= corner + 25.0) || (near_t && left_d <= corner))  return TILE_TOP_LEFT;
    if ((near_r && top_d <= corner + 25.0) || (near_t && right_d <= corner)) return TILE_TOP_RIGHT;
    if ((near_l && bottom_d <= corner)     || (near_b && left_d <= corner))  return TILE_BOTTOM_LEFT;
    if ((near_r && bottom_d <= corner)     || (near_b && right_d <= corner)) return TILE_BOTTOM_RIGHT;

    if (near_t) return TILE_MAXIMIZE;
    if (near_l) return TILE_LEFT;
    if (near_r) return TILE_RIGHT;
    if (near_b) return TILE_BOTTOM;
    return TILE_NONE;
}

void tile_snap_on_mouse_drag(CGPoint pt, int gap_px) {
    if (!g_snap_tracking || !g_snap_have_win_origin) return;

    if (!g_snap_is_window_drag) {
        double dx = fabs(pt.x - g_snap_down_pt.x);
        double dy = fabs(pt.y - g_snap_down_pt.y);
        if (dx < 10.0 && dy < 10.0) return;

        /* Confirm the focused window actually moved (ignore text selection / file drags) */
        AXUIElementRef app = NULL, win = NULL;
        if (get_focused_window(&app, &win, NULL)) {
            CGRect f;
            if (ax_get_frame(win, &f)) {
                if (fabs(f.origin.x - g_snap_win_start_origin.x) > 4.0 ||
                    fabs(f.origin.y - g_snap_win_start_origin.y) > 4.0) {
                    g_snap_is_window_drag = true;
                }
            }
            CFRelease(win);
            CFRelease(app);
        }
    }

    if (g_snap_is_window_drag) {
        CGRect scr = CGRectZero;
        tile_action_t act = snap_action_for_point(pt, &scr);
        if (act != TILE_NONE && k_specs[act].is_grid) {
            const tile_spec_t *sp = &k_specs[act];
            CGRect preview = grid_rect(scr, sp->fx, sp->fy, sp->fw, sp->fh, gap_px > 0 ? gap_px : 6);
            overlay_show(preview);
        } else {
            overlay_hide();
        }
    }
}

tile_action_t tile_snap_on_mouse_up(CGPoint pt, int gap_px) {
    bool was_drag = g_snap_tracking && g_snap_is_window_drag;
    g_snap_tracking = false;
    g_snap_is_window_drag = false;
    g_snap_have_win_origin = false;
    overlay_hide();
    if (!was_drag) return TILE_NONE;

    tile_action_t act = snap_action_for_point(pt, NULL);
    if (act != TILE_NONE) {
        tile_execute(act, gap_px);
    }
    return act;
}
