#include "config.h"
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

void config_init(logid_config_t *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    cfg->smartshift_mode = 2; /* ratchet */
    cfg->smartshift_threshold = 30;
    cfg->smartshift_torque = 50;
    cfg->hires = true;
    cfg->tiling_enabled = true;
    cfg->tiling_snap_areas = true;
    cfg->tiling_gap = 0;
    tile_init_default_shortcuts(cfg->tile_shortcuts);
    cfg->trackpad_enabled = true;
    cfg->trackpad_gestures[TP_CLICK_3] = ACTION_MIDDLE_CLICK;
    bsp_config_init(&cfg->bsp);
}

static char *trim(char *s) {
    while (*s && isspace((unsigned char)*s)) s++;
    char *end = s + strlen(s);
    while (end > s && isspace((unsigned char)end[-1])) *--end = '\0';
    return s;
}

static bool parse_bool(const char *v) {
    return (strcmp(v, "1") == 0 || strcasecmp(v, "true") == 0 || strcasecmp(v, "yes") == 0);
}

bool config_resolve_path(const char *path, char *out, size_t out_cap) {
    if (path && *path) {
        snprintf(out, out_cap, "%s", path);
        return true;
    }
    const char *home = getenv("HOME");
    if (!home) return false;
    snprintf(out, out_cap, "%s/.config/logid-c/config.ini", home);
    return true;
}

bool config_load(logid_config_t *cfg, const char *path) {
    char resolved[512];
    if (!config_resolve_path(path, resolved, sizeof(resolved))) return false;

    FILE *f = fopen(resolved, "r");
    if (!f) return false;

    char line[256];
    char section[64] = "";

    while (fgets(line, sizeof(line), f)) {
        char *s = trim(line);
        if (*s == '\0' || *s == '#' || *s == ';') continue;

        if (*s == '[') {
            char *close = strchr(s, ']');
            if (close) {
                *close = '\0';
                snprintf(section, sizeof(section), "%s", trim(s + 1));
            }
            continue;
        }

        char *eq = strchr(s, '=');
        if (!eq) continue;
        *eq = '\0';
        char *key = trim(s);
        char *val_raw = eq + 1;
        /* Strip inline comments (# or ;) */
        char *comment = strpbrk(val_raw, "#;");
        if (comment) *comment = '\0';
        char *val = trim(val_raw);

        if (strcasecmp(section, "mx_master") == 0) {
            if (strcasecmp(key, "dpi") == 0) {
                cfg->has_dpi = true;
                cfg->dpi = (uint16_t)atoi(val);
            } else if (strcasecmp(key, "smartshift_mode") == 0) {
                cfg->has_smartshift = true;
                if (strcasecmp(val, "freespin") == 0) cfg->smartshift_mode = 1;
                else cfg->smartshift_mode = 2;
            } else if (strcasecmp(key, "smartshift_threshold") == 0) {
                cfg->has_smartshift = true;
                cfg->smartshift_threshold = (uint8_t)atoi(val);
            } else if (strcasecmp(key, "smartshift_torque") == 0) {
                cfg->has_smartshift = true;
                cfg->smartshift_torque = (uint8_t)atoi(val);
            } else if (strcasecmp(key, "hires") == 0) {
                cfg->has_hires_wheel = true;
                cfg->hires = parse_bool(val);
            } else if (strcasecmp(key, "invert_scroll") == 0) {
                cfg->has_hires_wheel = true;
                cfg->invert_scroll = parse_bool(val);
            } else if (strcasecmp(key, "invert_thumbwheel") == 0) {
                cfg->has_thumbwheel = true;
                cfg->invert_thumbwheel = parse_bool(val);
            } else if (strcasecmp(key, "thumbwheel_mode") == 0) {
                cfg->has_thumbwheel = true;
                cfg->thumbwheel_volume = (strcasecmp(val, "volume") == 0);
            }
        } else if (strcasecmp(section, "mx_keys") == 0) {
            if (strcasecmp(key, "fn_lock") == 0) {
                cfg->has_fn_lock = true;
                cfg->fn_lock = parse_bool(val);
            } else if (strcasecmp(key, "backlight") == 0) {
                cfg->has_backlight = true;
                cfg->backlight_enabled = parse_bool(val);
            } else if (strcasecmp(key, "backlight_level") == 0) {
                cfg->has_backlight = true;
                cfg->backlight_level = (uint8_t)atoi(val);
            } else if (strcasecmp(key, "os_layout") == 0) {
                cfg->has_os_layout = true;
                cfg->os_layout = (uint8_t)atoi(val);
            } else if (strcasecmp(key, "disable_keys_mask") == 0) {
                cfg->has_disable_keys = true;
                cfg->disable_keys_mask = (uint8_t)strtol(val, NULL, 0);
            }
        } else if (strcasecmp(section, "gestures") == 0) {
            if (strcasecmp(key, "threshold") == 0)     cfg->gesture_threshold = atoi(val);
            else if (strcasecmp(key, "click") == 0)    cfg->gesture_click = action_parse(val);
            else if (strcasecmp(key, "up") == 0)       cfg->gesture_up = action_parse(val);
            else if (strcasecmp(key, "down") == 0)     cfg->gesture_down = action_parse(val);
            else if (strcasecmp(key, "left") == 0)     cfg->gesture_left = action_parse(val);
            else if (strcasecmp(key, "right") == 0)    cfg->gesture_right = action_parse(val);
        } else if (strcasecmp(section, "buttons") == 0) {
            if (strcasecmp(key, "mode_shift") == 0)    cfg->btn_mode_shift = action_parse(val);
            else if (strcasecmp(key, "back") == 0)     cfg->btn_back = action_parse(val);
            else if (strcasecmp(key, "forward") == 0)  cfg->btn_forward = action_parse(val);
            else if (strcasecmp(key, "middle") == 0)   cfg->btn_middle = action_parse(val);
        } else if (strcasecmp(section, "tiling") == 0) {
            if (strcasecmp(key, "enabled") == 0) {
                cfg->tiling_enabled = parse_bool(val);
            } else if (strcasecmp(key, "snap_areas") == 0) {
                cfg->tiling_snap_areas = parse_bool(val);
            } else if (strcasecmp(key, "gap") == 0) {
                cfg->tiling_gap = atoi(val);
                if (cfg->tiling_gap < 0) cfg->tiling_gap = 0;
                if (cfg->tiling_gap > 64) cfg->tiling_gap = 64;
            } else {
                tile_action_t act = tile_parse_action(key);
                if (act != TILE_NONE) {
                    tile_parse_shortcut(val, &cfg->tile_shortcuts[act]);
                }
            }
        } else if (strcasecmp(section, "trackpad") == 0) {
            if (strcasecmp(key, "enabled") == 0) {
                cfg->trackpad_enabled = parse_bool(val);
            } else {
                trackpad_gesture_t g = trackpad_parse_gesture(key);
                if (g != TP_NONE) {
                    cfg->trackpad_gestures[g] = action_parse(val);
                }
            }
        } else if (strcasecmp(section, "bsp") == 0) {
            if (strcasecmp(key, "enabled") == 0)                  cfg->bsp.enabled = parse_bool(val);
            else if (strcasecmp(key, "layout") == 0)              cfg->bsp.layout = bsp_parse_layout(val);
            else if (strcasecmp(key, "focus_follows_mouse") == 0) cfg->bsp.focus_follows_mouse = bsp_parse_ffm(val);
            else if (strcasecmp(key, "top_padding") == 0)         cfg->bsp.top_padding = atoi(val);
            else if (strcasecmp(key, "bottom_padding") == 0)      cfg->bsp.bottom_padding = atoi(val);
            else if (strcasecmp(key, "left_padding") == 0)        cfg->bsp.left_padding = atoi(val);
            else if (strcasecmp(key, "right_padding") == 0)       cfg->bsp.right_padding = atoi(val);
            else if (strcasecmp(key, "window_gap") == 0)          cfg->bsp.window_gap = atoi(val);
            else if (strcasecmp(key, "split_ratio") == 0)         cfg->bsp.split_ratio = atof(val);
            else if (strcasecmp(key, "float_apps") == 0) {
                snprintf(cfg->bsp.float_apps, sizeof(cfg->bsp.float_apps), "%s", val);
            } else {
                bsp_action_t act = bsp_parse_action(key);
                if (act != BSP_ACT_NONE) {
                    tile_parse_shortcut(val, &cfg->bsp.shortcuts[act]);
                }
            }
        } else if (strcasecmp(section, "mx_keys_remap") == 0) {
            if (strcasecmp(val, "none") != 0 && cfg->key_remap_count < MAX_KEY_REMAPS) {
                mx_key_remap_t *r = &cfg->key_remaps[cfg->key_remap_count++];
                snprintf(r->key_name, sizeof(r->key_name), "%s", key);
                snprintf(r->action, sizeof(r->action), "%s", val);
            }
        } else if (strcasecmp(section, "daemon") == 0) {
            if (strcasecmp(key, "menubar") == 0) cfg->menubar_enabled = parse_bool(val);
        } else if (strcasecmp(section, "radial") == 0) {
            if (strcasecmp(key, "enabled") == 0) {
                cfg->radial_enabled = parse_bool(val);
            } else if (strcasecmp(key, "shortcut") == 0) {
                tile_parse_shortcut(val, &cfg->radial_shortcut);
            }
        }
    }

    fclose(f);
    return true;
}

bool config_save(const logid_config_t *cfg, const char *path) {
    char resolved[512];
    if (!config_resolve_path(path, resolved, sizeof(resolved))) return false;

    if (!path || !*path) {
        const char *home = getenv("HOME");
        if (home) {
            char dir[512];
            snprintf(dir, sizeof(dir), "%s/.config", home);
            mkdir(dir, 0755);
            snprintf(dir, sizeof(dir), "%s/.config/logid-c", home);
            mkdir(dir, 0755);
        }
    }

    FILE *f = fopen(resolved, "w");
    if (!f) return false;

    fprintf(f, "# logid-c configuration\n\n");
    fprintf(f, "[mx_master]\n");
    fprintf(f, "dpi = %u\n", cfg->has_dpi ? cfg->dpi : 1600);
    fprintf(f, "smartshift_mode = %s\n", cfg->smartshift_mode == 1 ? "freespin" : "ratchet");
    fprintf(f, "smartshift_threshold = %u\n", cfg->smartshift_threshold);
    fprintf(f, "smartshift_torque = %u\n", cfg->smartshift_torque);
    fprintf(f, "hires = %s\n", cfg->hires ? "true" : "false");
    fprintf(f, "invert_scroll = %s\n", cfg->invert_scroll ? "true" : "false");
    fprintf(f, "invert_thumbwheel = %s\n", cfg->invert_thumbwheel ? "true" : "false");
    fprintf(f, "thumbwheel_mode = %s\n\n", cfg->thumbwheel_volume ? "volume" : "horizontal");

    fprintf(f, "[mx_keys]\n");
    fprintf(f, "fn_lock = %s\n", cfg->fn_lock ? "true" : "false");
    fprintf(f, "backlight = %s\n", cfg->backlight_enabled ? "true" : "false");
    fprintf(f, "backlight_level = %u\n", cfg->backlight_level);
    if (cfg->has_os_layout) {
        fprintf(f, "os_layout = %u\n", cfg->os_layout);
    }
    if (cfg->has_disable_keys) {
        fprintf(f, "disable_keys_mask = 0x%02X\n", cfg->disable_keys_mask);
    }
    fprintf(f, "\n");

    if (cfg->key_remap_count > 0) {
        fprintf(f, "[mx_keys_remap]\n");
        for (size_t i = 0; i < cfg->key_remap_count; i++) {
            fprintf(f, "%s = %s\n", cfg->key_remaps[i].key_name, cfg->key_remaps[i].action);
        }
        fprintf(f, "\n");
    }

    fprintf(f, "[gestures]\n");
    fprintf(f, "threshold = %d\n", cfg->gesture_threshold > 0 ? cfg->gesture_threshold : 50);
    fprintf(f, "click = %s\n", action_name(cfg->gesture_click));
    fprintf(f, "up = %s\n", action_name(cfg->gesture_up));
    fprintf(f, "down = %s\n", action_name(cfg->gesture_down));
    fprintf(f, "left = %s\n", action_name(cfg->gesture_left));
    fprintf(f, "right = %s\n\n", action_name(cfg->gesture_right));

    fprintf(f, "[buttons]\n");
    fprintf(f, "mode_shift = %s\n", action_name(cfg->btn_mode_shift));
    fprintf(f, "back = %s\n", action_name(cfg->btn_back));
    fprintf(f, "forward = %s\n", action_name(cfg->btn_forward));
    fprintf(f, "middle = %s\n\n", action_name(cfg->btn_middle));

    fprintf(f, "[tiling]\n");
    fprintf(f, "enabled = %s\n", cfg->tiling_enabled ? "true" : "false");
    fprintf(f, "snap_areas = %s\n", cfg->tiling_snap_areas ? "true" : "false");
    fprintf(f, "gap = %d\n", cfg->tiling_gap);
    for (int i = 1; i < TILE_COUNT; i++) {
        if (cfg->tile_shortcuts[i].enabled) {
            const tile_meta_t *m = tile_get_meta((tile_action_t)i);
            char sc[64];
            tile_format_shortcut(&cfg->tile_shortcuts[i], sc, sizeof(sc));
            if (m && m->name) fprintf(f, "%s = %s\n", m->name, sc);
        }
    }
    fprintf(f, "\n[trackpad]\n");
    fprintf(f, "enabled = %s\n", cfg->trackpad_enabled ? "true" : "false");
    for (int i = 1; i < TP_COUNT; i++) {
        if (cfg->trackpad_gestures[i] != ACTION_NONE) {
            const trackpad_meta_t *m = trackpad_get_meta((trackpad_gesture_t)i);
            if (m && m->name) fprintf(f, "%s = %s\n", m->name, action_name(cfg->trackpad_gestures[i]));
        }
    }

    fprintf(f, "\n[bsp]\n");
    fprintf(f, "enabled = %s\n", cfg->bsp.enabled ? "true" : "false");
    fprintf(f, "layout = %s\n", bsp_layout_name(cfg->bsp.layout));
    fprintf(f, "focus_follows_mouse = %s\n", bsp_ffm_name(cfg->bsp.focus_follows_mouse));
    fprintf(f, "top_padding = %d\n", cfg->bsp.top_padding);
    fprintf(f, "bottom_padding = %d\n", cfg->bsp.bottom_padding);
    fprintf(f, "left_padding = %d\n", cfg->bsp.left_padding);
    fprintf(f, "right_padding = %d\n", cfg->bsp.right_padding);
    fprintf(f, "window_gap = %d\n", cfg->bsp.window_gap);
    fprintf(f, "split_ratio = %.2f\n", cfg->bsp.split_ratio);
    fprintf(f, "float_apps = %s\n", cfg->bsp.float_apps);
    for (int i = 1; i < BSP_ACT_COUNT; i++) {
        if (cfg->bsp.shortcuts[i].enabled) {
            char sc[64];
            tile_format_shortcut(&cfg->bsp.shortcuts[i], sc, sizeof(sc));
            fprintf(f, "%s = %s\n", bsp_action_name((bsp_action_t)i), sc);
        }
    }

    fprintf(f, "\n[daemon]\n");
    fprintf(f, "menubar = %s\n", cfg->menubar_enabled ? "true" : "false");

    fclose(f);
    return true;
}
