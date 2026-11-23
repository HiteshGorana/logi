#include "reprog.h"
#include "hidpp.h"
#include "inject.h"
#include "log.h"
#include "mx_master.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

bool reprog_set_divert(hid_endpoint_t *ep, uint8_t dev_idx,
                       uint16_t cid, bool divert, bool raw_xy) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_REPROG_CONTROLS_V4, &feat_idx)) {
        return false;
    }
    /* flags: bit0=divert, bit1=dvalid, bit4=rawXY, bit5=rvalid */
    uint8_t flags = (uint8_t)(0x02 | (divert ? 0x01 : 0x00));
    if (raw_xy) {
        flags |= (uint8_t)(0x20 | 0x10);
    }
    uint8_t params[3] = {
        (uint8_t)((cid >> 8) & 0xFF),
        (uint8_t)(cid & 0xFF),
        flags,
    };
    /* func 0x03: setCidReporting */
    return hidpp20_request(ep, dev_idx, feat_idx, 0x03, params, 3, NULL, 0);
}

static void run_action(reprog_state_t *st, action_kind_t act) {
    if (act == ACTION_NONE) return;
    log_info("reprog", "action -> %s", action_name(act));
    if (act == ACTION_SMARTSHIFT_TOGGLE) {
        smartshift_state_t ss = mx_master_get_smartshift(st->ep, st->dev_idx);
        if (ss.supported) {
            uint8_t next_mode = (ss.wheel_mode == WHEEL_MODE_FREESPIN)
                                    ? WHEEL_MODE_RATCHET
                                    : WHEEL_MODE_FREESPIN;
            mx_master_set_smartshift(st->ep, st->dev_idx, next_mode,
                                     ss.auto_disengage, ss.torque);
        }
        return;
    }
    inject_action(act);
}

/* 17 customizable top-row keys on MX Keys S in left-to-right physical order */
static const char *MX_KEYS_S_ORDER[17] = {
    "brightness_down", "brightness_up", "backlight_down", "backlight_up",
    "dictation", "emoji", "mic_mute",
    "prev_track", "play_pause", "next_track",
    "mute", "volume_down", "volume_up",
    "calculator", "screen_capture", "look_up", "lock",
};

static int mx_key_name_to_index(const char *name) {
    for (int i = 0; i < 17; i++) {
        if (strcasecmp(name, MX_KEYS_S_ORDER[i]) == 0) return i;
    }
    return -1;
}

static size_t enumerate_divertable_cids(hid_endpoint_t *ep, uint8_t dev_idx,
                                        uint8_t feat_idx, uint16_t *out, size_t cap) {
    uint8_t count_resp[16] = {0};
    if (!hidpp20_request(ep, dev_idx, feat_idx, 0x00, NULL, 0, count_resp, sizeof(count_resp))) {
        return 0;
    }
    uint8_t total = count_resp[0];
    size_t n = 0;
    for (uint8_t idx = 0; idx < total && n < cap; idx++) {
        uint8_t p[1] = { idx };
        uint8_t info[16] = {0};
        if (!hidpp20_request(ep, dev_idx, feat_idx, 0x01, p, 1, info, sizeof(info))) continue;
        uint16_t cid = (uint16_t)((info[0] << 8) | info[1]);
        uint8_t flags = info[4];
        /* Exclude Easy-Switch host keys (0x00D1-0x00D3) and non-divertable controls (bit 5) */
        if (cid >= 0x00D1 && cid <= 0x00D3) continue;
        if ((flags & 0x20) == 0) continue;
        out[n++] = cid;
    }
    return n;
}

static void record_divert(reprog_state_t *st, uint16_t cid) {
    if (st->diverted_count < (sizeof(st->diverted_cids) / sizeof(st->diverted_cids[0]))) {
        st->diverted_cids[st->diverted_count++] = cid;
    }
}

bool reprog_setup(reprog_state_t *st, hid_endpoint_t *ep,
                  uint8_t dev_idx, const logid_config_t *cfg) {
    memset(st, 0, sizeof(*st));
    st->ep = ep;
    st->dev_idx = dev_idx;
    st->cfg = *cfg;

    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_REPROG_CONTROLS_V4, &st->reprog_feat_idx)) {
        return false;
    }

    char dev_name[64];
    uint8_t dev_type = 0xFF;
    hidpp_get_device_name(ep, dev_idx, dev_name, sizeof(dev_name), &dev_type);

    if (dev_type == 0) {
        /* Dynamic 0x1B04 key remapping for keyboards (device_type == 0) */
        if (cfg->key_remap_count == 0) return false;
        uint16_t prog_cids[32];
        size_t prog_n = enumerate_divertable_cids(ep, dev_idx, st->reprog_feat_idx, prog_cids, 32);
        for (size_t i = 0; i < cfg->key_remap_count && st->key_binding_count < MAX_KEY_REMAPS; i++) {
            const mx_key_remap_t *r = &cfg->key_remaps[i];
            if (!r->action[0] || strcasecmp(r->action, "none") == 0) continue;
            uint16_t cid = 0;
            if (strncasecmp(r->key_name, "0x", 2) == 0) {
                cid = (uint16_t)strtoul(r->key_name, NULL, 16);
            } else {
                int idx = mx_key_name_to_index(r->key_name);
                /* When Fn Lock is ON, F1-F12 (indices 0..11) are intercepted as plain
                   F-keys in CGEventTap so Fn+F1..F12 keep their native media functions. */
                if (cfg->fn_lock && idx >= 0 && idx < 12) continue;
                if (idx >= 0 && (size_t)idx < prog_n) {
                    cid = prog_cids[idx];
                }
            }
            if (cid != 0 && reprog_set_divert(ep, dev_idx, cid, true, false)) {
                record_divert(st, cid);
                reprog_key_binding_t *b = &st->key_bindings[st->key_binding_count++];
                b->cid = cid;
                snprintf(b->action, sizeof(b->action), "%s", r->action);
                log_info("reprog", "Divert key %s (CID 0x%04X) -> %s", r->key_name, cid, r->action);
            }
        }
        return st->key_binding_count > 0;
    }

    bool any_gesture = (cfg->gesture_click != ACTION_NONE ||
                        cfg->gesture_up != ACTION_NONE ||
                        cfg->gesture_down != ACTION_NONE ||
                        cfg->gesture_left != ACTION_NONE ||
                        cfg->gesture_right != ACTION_NONE);
    if (any_gesture) {
        bool ok = reprog_set_divert(ep, dev_idx, CID_GESTURE_BTN, true, true);
        if (ok) record_divert(st, CID_GESTURE_BTN);
        log_info("reprog", "Divert Gesture 0x%04X + RawXY (%s)", CID_GESTURE_BTN, ok ? "ok" : "fail");
    }
    if (cfg->btn_mode_shift != ACTION_NONE) {
        if (reprog_set_divert(ep, dev_idx, CID_MODE_SHIFT, true, false)) {
            record_divert(st, CID_MODE_SHIFT);
        }
    }
    if (cfg->btn_back != ACTION_NONE) {
        if (reprog_set_divert(ep, dev_idx, CID_BACK_BTN, true, false)) {
            record_divert(st, CID_BACK_BTN);
        }
    }
    if (cfg->btn_forward != ACTION_NONE) {
        if (reprog_set_divert(ep, dev_idx, CID_FORWARD_BTN, true, false)) {
            record_divert(st, CID_FORWARD_BTN);
        }
    }
    if (cfg->btn_middle != ACTION_NONE) {
        if (reprog_set_divert(ep, dev_idx, CID_MIDDLE_BTN, true, false)) {
            record_divert(st, CID_MIDDLE_BTN);
        }
    }

    /* If device supports 0x2150 Thumbwheel (MX Master 3/3S) and volume mode is enabled, divert it */
    if (cfg->thumbwheel_volume &&
        hidpp_get_feature_index(ep, dev_idx, FEAT_THUMBWHEEL, &st->thumb_feat_idx)) {
        bool ok = mx_master_set_thumbwheel(ep, dev_idx, cfg->invert_thumbwheel, true);
        if (ok) st->thumb_diverted = true;
        printf("[reprog] Divert Thumbwheel (0x2150) -> volume (%s)\n", ok ? "ok" : "fail");
    }
    return true;
}

void reprog_teardown(reprog_state_t *st) {
    if (!st || !st->ep) return;
    for (size_t i = 0; i < st->diverted_count; i++) {
        bool ok = reprog_set_divert(st->ep, st->dev_idx, st->diverted_cids[i], false, false);
        log_info("reprog", "Restore CID 0x%04X (%s)", st->diverted_cids[i], ok ? "ok" : "fail");
    }
    st->diverted_count = 0;
    if (st->thumb_diverted) {
        bool ok = mx_master_set_thumbwheel(st->ep, st->dev_idx, st->cfg.invert_thumbwheel, false);
        log_info("reprog", "Restore Thumbwheel 0x2150 (%s)", ok ? "ok" : "fail");
        st->thumb_diverted = false;
    }
}

static bool cid_in_list(uint16_t cid, const uint16_t list[4]) {
    if (cid == 0) return false;
    for (int i = 0; i < 4; i++) {
        if (list[i] == cid) return true;
    }
    return false;
}

void reprog_on_report(reprog_state_t *st, const uint8_t *report, size_t len) {
    if (!st || len < 8) return;
    if (report[1] != st->dev_idx) return;

    /* Thumbwheel (0x2150) diverted rotation event -> Volume Up/Down */
    if (st->thumb_feat_idx != 0 && report[2] == st->thumb_feat_idx) {
        uint8_t func_id = (uint8_t)((report[3] >> 4) & 0x0F);
        if (func_id == 0x00) {
            int16_t rot = (int16_t)((report[4] << 8) | report[5]);
            st->thumb_accum += rot;
            const int32_t step = 15;
            while (st->thumb_accum >= step) {
                inject_action(ACTION_VOLUME_UP);
                st->thumb_accum -= step;
            }
            while (st->thumb_accum <= -step) {
                inject_action(ACTION_VOLUME_DOWN);
                st->thumb_accum += step;
            }
        }
        return;
    }

    if (report[2] != st->reprog_feat_idx) return;

    uint8_t func_id = (uint8_t)((report[3] >> 4) & 0x0F);

    if (func_id == 0x00) {
        /* divertedButtonsEvent: up to 4 big-endian uint16 CIDs starting at report[4] */
        uint16_t cur[4] = {0};
        for (int i = 0; i < 4 && (size_t)(4 + i * 2 + 1) < len; i++) {
            cur[i] = (uint16_t)((report[4 + i * 2] << 8) | report[4 + i * 2 + 1]);
        }

        bool was_gest = cid_in_list(CID_GESTURE_BTN, st->prev_cids);
        bool is_gest  = cid_in_list(CID_GESTURE_BTN, cur);

        if (!was_gest && is_gest) {
            st->gesture_active = true;
            st->dx = 0;
            st->dy = 0;
        } else if (was_gest && !is_gest) {
            st->gesture_active = false;
            int32_t thr = st->cfg.gesture_threshold > 0 ? st->cfg.gesture_threshold : 50;
            int32_t adx = abs(st->dx);
            int32_t ady = abs(st->dy);
            if (adx < thr && ady < thr) {
                run_action(st, st->cfg.gesture_click);
            } else if (adx >= ady) {
                run_action(st, st->dx > 0 ? st->cfg.gesture_right : st->cfg.gesture_left);
            } else {
                run_action(st, st->dy > 0 ? st->cfg.gesture_down : st->cfg.gesture_up);
            }
        }

        /* Handle newly pressed non-gesture diverted buttons */
        for (int i = 0; i < 4; i++) {
            uint16_t c = cur[i];
            if (c == 0 || c == CID_GESTURE_BTN) continue;
            if (!cid_in_list(c, st->prev_cids)) {
                if (c == CID_MODE_SHIFT)  run_action(st, st->cfg.btn_mode_shift);
                if (c == CID_BACK_BTN)    run_action(st, st->cfg.btn_back);
                if (c == CID_FORWARD_BTN) run_action(st, st->cfg.btn_forward);
                if (c == CID_MIDDLE_BTN)  run_action(st, st->cfg.btn_middle);
                for (size_t k = 0; k < st->key_binding_count; k++) {
                    if (st->key_bindings[k].cid == c) {
                        const char *act = st->key_bindings[k].action;
                        if (strncasecmp(act, "exec:", 5) == 0) {
                            log_info("reprog", "exec -> %s", act + 5);
                            inject_shell_command(act + 5);
                        } else {
                            run_action(st, action_parse(act));
                        }
                    }
                }
            }
        }

        memcpy(st->prev_cids, cur, sizeof(cur));
    } else if (func_id == 0x01 && st->gesture_active) {
        /* divertedRawXYEvent: signed 16-bit big-endian dx, dy at report[4..7] */
        int16_t dx = (int16_t)((report[4] << 8) | report[5]);
        int16_t dy = (int16_t)((report[6] << 8) | report[7]);
        st->dx += dx;
        st->dy += dy;
    }
}
