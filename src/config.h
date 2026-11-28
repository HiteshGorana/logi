#ifndef CONFIG_H
#define CONFIG_H

#include "bsp.h"
#include "inject.h"
#include "tile.h"
#include "trackpad.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define MAX_KEY_REMAPS 24

typedef struct {
    char key_name[32];
    char action[128];
} mx_key_remap_t;

typedef struct {
    /* [mx_master] */
    bool has_dpi;
    uint16_t dpi;

    bool has_smartshift;
    uint8_t smartshift_mode;      /* 1 = freespin, 2 = ratchet */
    uint8_t smartshift_threshold; /* 1..254, 255 = off */
    uint8_t smartshift_torque;    /* 0..100 */

    bool has_hires_wheel;
    bool hires;
    bool invert_scroll;

    bool has_thumbwheel;
    bool invert_thumbwheel;
    bool thumbwheel_volume; /* true = map thumbwheel horizontal scroll to volume up/down */

    /* [mx_keys] */
    bool has_fn_lock;
    bool fn_lock;

    bool has_backlight;
    bool backlight_enabled;
    uint8_t backlight_level;

    bool has_os_layout;
    uint8_t os_layout;

    bool has_disable_keys;
    uint8_t disable_keys_mask;

    /* [mx_keys_remap] */
    mx_key_remap_t key_remaps[MAX_KEY_REMAPS];
    size_t key_remap_count;

    /* [gestures] */
    int32_t gesture_threshold;
    action_kind_t gesture_click;
    action_kind_t gesture_up;
    action_kind_t gesture_down;
    action_kind_t gesture_left;
    action_kind_t gesture_right;

    /* [buttons] */
    action_kind_t btn_mode_shift;
    action_kind_t btn_back;
    action_kind_t btn_forward;
    action_kind_t btn_middle;

    /* [tiling] */
    bool tiling_enabled;
    bool tiling_snap_areas;
    int tiling_gap;
    tile_shortcut_t tile_shortcuts[TILE_COUNT];

    /* [trackpad] */
    bool trackpad_enabled;
    action_kind_t trackpad_gestures[TP_COUNT];

    /* [bsp] */
    bsp_config_t bsp;

    /* [daemon] */
    bool menubar_enabled;

    /* [radial] */
    bool radial_enabled;
    tile_shortcut_t radial_shortcut;
} logid_config_t;

/* Initialize config with defaults (nothing forced until parsed). */
void config_init(logid_config_t *cfg);

/* Load INI config from path (if NULL, tries ~/.config/logid-c/config.ini).
 * Returns true if file was opened and parsed. */
bool config_load(logid_config_t *cfg, const char *path);

/* Resolve path (or default ~/.config/logid-c/config.ini) into out. */
bool config_resolve_path(const char *path, char *out, size_t out_cap);

/* Save config as a clean INI file to path (creating ~/.config/logid-c if needed). */
bool config_save(const logid_config_t *cfg, const char *path);

#endif /* CONFIG_H */
