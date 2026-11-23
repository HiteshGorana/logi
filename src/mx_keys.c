#include "mx_keys.h"
#include "hidpp.h"

bool mx_keys_set_fn_lock(hid_endpoint_t *ep, uint8_t dev_idx, bool fn_lock) {
    uint8_t feat_idx = 0;

    /* 0x40A3 (K375s / MX Keys / MX Keys S): func 0x01 setGlobalFnInversion(host=0xFF, state)
       state=0x00 -> standard F1-F12 (Fn Lock ON); state=0x01 -> media/special keys (Fn Lock OFF). */
    if (hidpp_get_feature_index(ep, dev_idx, FEAT_K375S_FN_INVERSION, &feat_idx)) {
        uint8_t params[2] = {0xFF, fn_lock ? 0x00 : 0x01};
        return hidpp20_request(ep, dev_idx, feat_idx, 0x01, params, 2, NULL, 0);
    }

    /* 0x40A2 (NewFnInversion) or 0x40A0 (FnInversion): func 0x01 setGlobalFnInversion(state) */
    if (hidpp_get_feature_index(ep, dev_idx, FEAT_NEW_FN_INVERSION, &feat_idx) ||
        hidpp_get_feature_index(ep, dev_idx, FEAT_FN_INVERSION, &feat_idx)) {
        uint8_t param = fn_lock ? 0x00 : 0x01;
        return hidpp20_request(ep, dev_idx, feat_idx, 0x01, &param, 1, NULL, 0);
    }
    return false;
}

bool mx_keys_set_backlight(hid_endpoint_t *ep, uint8_t dev_idx,
                           bool enabled, uint8_t level) {
    uint8_t feat_idx = 0;

    /* 0x1982 (BacklightV2): func 0x01 setBacklightConfig(config, options, effect) */
    if (hidpp_get_feature_index(ep, dev_idx, FEAT_BACKLIGHT_V2, &feat_idx)) {
        uint8_t config = enabled ? 0x01 : 0x00;
        /* options: 0x00 = automatic, 0x08 = manual level in bits 0..2 or separate func */
        uint8_t params[3] = {config, 0x00, 0x00};
        bool ok = hidpp20_request(ep, dev_idx, feat_idx, 0x01, params, 3, NULL, 0);
        if (ok && enabled && level > 0) {
            /* func 0x03: setBacklightLevel (if supported) */
            hidpp20_request(ep, dev_idx, feat_idx, 0x03, &level, 1, NULL, 0);
        }
        return ok;
    }

    /* 0x1983 (BacklightV3) */
    if (hidpp_get_feature_index(ep, dev_idx, FEAT_BACKLIGHT_V3, &feat_idx)) {
        uint8_t params[2] = {enabled ? 0x01 : 0x00, level};
        return hidpp20_request(ep, dev_idx, feat_idx, 0x01, params, 2, NULL, 0);
    }
    return false;
}

bool mx_keys_set_os_layout(hid_endpoint_t *ep, uint8_t dev_idx, uint8_t os_index) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_MULTI_PLATFORM, &feat_idx)) {
        return false;
    }
    /* func 0x03: setHostPlatform(host=0xFF current, platform_index) */
    uint8_t params[2] = {0xFF, os_index};
    return hidpp20_request(ep, dev_idx, feat_idx, 0x03, params, 2, NULL, 0);
}

bool mx_keys_set_disabled_keys(hid_endpoint_t *ep, uint8_t dev_idx, uint8_t mask) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_DISABLE_KEYS, &feat_idx)) {
        return false;
    }
    /* func 0x02: setDisabledKeys */
    return hidpp20_request(ep, dev_idx, feat_idx, 0x02, &mask, 1, NULL, 0);
}
