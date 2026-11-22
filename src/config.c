#include "config.h"
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

void config_init(logid_config_t *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    cfg->smartshift_mode = 2; /* ratchet */
    cfg->smartshift_threshold = 30;
    cfg->smartshift_torque = 50;
    cfg->hires = true;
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

bool config_load(logid_config_t *cfg, const char *path) {
    char default_path[512];
    if (!path) {
        const char *home = getenv("HOME");
        if (!home) return false;
        snprintf(default_path, sizeof(default_path), "%s/.config/logid-c/config.ini", home);
        path = default_path;
    }

    FILE *f = fopen(path, "r");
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
        }
    }

    fclose(f);
    return true;
}
