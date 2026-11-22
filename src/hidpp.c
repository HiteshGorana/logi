#include "hidpp.h"
#include <string.h>

#define DEFAULT_TIMEOUT_MS 400

bool hidpp20_request(hid_endpoint_t *ep, uint8_t dev_idx,
                     uint8_t feat_idx, uint8_t func_id,
                     const uint8_t *params, size_t params_len,
                     uint8_t *out_params, size_t out_cap) {
    uint8_t tx[HIDPP_LONG_LEN];
    memset(tx, 0, sizeof(tx));
    tx[0] = HIDPP_REPORT_LONG;
    tx[1] = dev_idx;
    tx[2] = feat_idx;
    tx[3] = (uint8_t)(((func_id & 0x0F) << 4) | (HIDPP_SW_ID & 0x0F));

    if (params && params_len > 0) {
        size_t copy = params_len > 16 ? 16 : params_len;
        memcpy(&tx[4], params, copy);
    }

    uint8_t rx[HIDPP_LONG_LEN];
    memset(rx, 0, sizeof(rx));
    size_t rx_len = hid_transport_exchange(ep, tx, sizeof(tx), rx, sizeof(rx), DEFAULT_TIMEOUT_MS);
    if (rx_len < 5) return false;
    if (rx[2] == 0x8F || rx[2] == 0xFF) return false; /* HID++ error */

    if (out_params && out_cap > 0) {
        size_t avail = rx_len > 4 ? rx_len - 4 : 0;
        size_t copy = avail < out_cap ? avail : out_cap;
        memcpy(out_params, &rx[4], copy);
    }
    return true;
}

bool hidpp_ping(hid_endpoint_t *ep, uint8_t dev_idx,
                uint8_t *ver_major, uint8_t *ver_minor) {
    uint8_t params[3] = {0x00, 0x00, 0xAA};
    uint8_t resp[16] = {0};
    if (!hidpp20_request(ep, dev_idx, 0x00, 0x01, params, 3, resp, sizeof(resp))) {
        return false;
    }
    if (resp[2] != 0xAA) return false;
    if (ver_major) *ver_major = resp[0];
    if (ver_minor) *ver_minor = resp[1];
    return true;
}

bool hidpp_get_feature_index(hid_endpoint_t *ep, uint8_t dev_idx,
                             uint16_t feature_id, uint8_t *out_index) {
    uint8_t params[2] = {
        (uint8_t)((feature_id >> 8) & 0xFF),
        (uint8_t)(feature_id & 0xFF),
    };
    uint8_t resp[16] = {0};
    if (!hidpp20_request(ep, dev_idx, 0x00, 0x00, params, 2, resp, sizeof(resp))) {
        return false;
    }
    if (resp[0] == 0) return false;
    if (out_index) *out_index = resp[0];
    return true;
}

size_t hidpp_enumerate_features(hid_endpoint_t *ep, uint8_t dev_idx,
                                hidpp_feature_t *out, size_t max_features) {
    uint8_t fset_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_FEATURE_SET, &fset_idx)) {
        return 0;
    }

    uint8_t resp[16] = {0};
    if (!hidpp20_request(ep, dev_idx, fset_idx, 0x00, NULL, 0, resp, sizeof(resp))) {
        return 0;
    }

    uint8_t count = resp[0];
    size_t written = 0;

    for (uint8_t i = 0; i <= count && written < max_features; i++) {
        uint8_t idx_param = i;
        memset(resp, 0, sizeof(resp));
        if (!hidpp20_request(ep, dev_idx, fset_idx, 0x01, &idx_param, 1, resp, sizeof(resp))) {
            continue;
        }
        out[written].index = i;
        out[written].id = (uint16_t)((resp[0] << 8) | resp[1]);
        out[written].type = resp[2];
        out[written].version = resp[3];
        written++;
    }
    return written;
}

bool hidpp_get_device_name(hid_endpoint_t *ep, uint8_t dev_idx,
                           char *name_buf, size_t name_cap,
                           uint8_t *out_type) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_DEVICE_NAME, &feat_idx)) {
        return false;
    }

    uint8_t resp[16] = {0};
    if (!hidpp20_request(ep, dev_idx, feat_idx, 0x00, NULL, 0, resp, sizeof(resp))) {
        return false;
    }
    uint8_t name_len = resp[0];
    if (name_len >= name_cap) name_len = (uint8_t)(name_cap - 1);

    size_t pos = 0;
    while (pos < name_len) {
        uint8_t offset = (uint8_t)pos;
        memset(resp, 0, sizeof(resp));
        if (!hidpp20_request(ep, dev_idx, feat_idx, 0x01, &offset, 1, resp, sizeof(resp))) {
            break;
        }
        size_t chunk = name_len - pos;
        if (chunk > 16) chunk = 16;
        memcpy(name_buf + pos, resp, chunk);
        pos += chunk;
    }
    name_buf[pos] = '\0';

    if (out_type) {
        memset(resp, 0, sizeof(resp));
        if (hidpp20_request(ep, dev_idx, feat_idx, 0x02, NULL, 0, resp, sizeof(resp))) {
            *out_type = resp[0];
        } else {
            *out_type = 0xFF;
        }
    }
    return true;
}

hidpp_battery_t hidpp_get_battery(hid_endpoint_t *ep, uint8_t dev_idx) {
    hidpp_battery_t bat = {.present = false, .level = 0, .charging = false};
    uint8_t feat_idx = 0;
    uint8_t resp[16] = {0};

    /* Try UnifiedBattery (0x1004) first */
    if (hidpp_get_feature_index(ep, dev_idx, FEAT_UNIFIED_BATTERY, &feat_idx)) {
        if (hidpp20_request(ep, dev_idx, feat_idx, 0x01, NULL, 0, resp, sizeof(resp))) {
            bat.present = true;
            bat.level = resp[0];
            bat.charging = (resp[2] >= 1 && resp[2] <= 3);
            return bat;
        }
    }

    /* Fallback: BatteryStatus (0x1000) */
    if (hidpp_get_feature_index(ep, dev_idx, FEAT_BATTERY_STATUS, &feat_idx)) {
        if (hidpp20_request(ep, dev_idx, feat_idx, 0x00, NULL, 0, resp, sizeof(resp))) {
            bat.present = true;
            bat.level = resp[0];
            bat.charging = (resp[2] >= 1 && resp[2] <= 4);
            return bat;
        }
    }
    return bat;
}

const char *hidpp_feature_name(uint16_t id) {
    switch (id) {
        case FEAT_ROOT:                return "Root";
        case FEAT_FEATURE_SET:         return "FeatureSet";
        case FEAT_DEVICE_INFO:         return "DeviceInformation";
        case FEAT_DEVICE_NAME:         return "DeviceTypeAndName";
        case FEAT_BATTERY_STATUS:      return "BatteryStatus";
        case FEAT_BATTERY_VOLTAGE:     return "BatteryVoltage";
        case FEAT_UNIFIED_BATTERY:     return "UnifiedBattery";
        case FEAT_CHANGE_HOST:         return "ChangeHost";
        case FEAT_HOSTS_INFO:          return "HostsInfo";
        case FEAT_BACKLIGHT_V2:        return "BacklightV2";
        case FEAT_BACKLIGHT_V3:        return "BacklightV3";
        case FEAT_REPROG_CONTROLS_V4:  return "ReprogControlsV4";
        case FEAT_SMARTSHIFT:          return "SmartShift";
        case FEAT_SMARTSHIFT_ENHANCED: return "SmartShiftEnhanced";
        case FEAT_HIRES_WHEEL:         return "HiResWheel";
        case FEAT_THUMBWHEEL:          return "Thumbwheel";
        case FEAT_ADJUSTABLE_DPI:      return "AdjustableDPI";
        case FEAT_FN_INVERSION:        return "FnInversion";
        case FEAT_NEW_FN_INVERSION:    return "NewFnInversion";
        case FEAT_K375S_FN_INVERSION:  return "K375sFnInversion";
        case FEAT_DISABLE_KEYS:        return "DisableKeys";
        case FEAT_MULTI_PLATFORM:      return "MultiPlatform";
        default:                       return "Unknown";
    }
}

const char *hidpp_device_type_name(uint8_t dev_type) {
    switch (dev_type) {
        case 0: return "Keyboard";
        case 1: return "RemoteControl";
        case 2: return "Numpad";
        case 3: return "Mouse";
        case 4: return "Trackpad";
        case 5: return "Trackball";
        case 6: return "Presenter";
        case 7: return "Receiver";
        default: return "Unknown";
    }
}
