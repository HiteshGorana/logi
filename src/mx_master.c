#include "mx_master.h"
#include "hidpp.h"
#include <string.h>

bool mx_master_get_dpi(hid_endpoint_t *ep, uint8_t dev_idx, uint16_t *out_dpi) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_ADJUSTABLE_DPI, &feat_idx)) {
        return false;
    }
    uint8_t sensor = 0;
    uint8_t resp[16] = {0};
    /* func 0x02: getSensorDpi */
    if (!hidpp20_request(ep, dev_idx, feat_idx, 0x02, &sensor, 1, resp, sizeof(resp))) {
        return false;
    }
    if (out_dpi) {
        *out_dpi = (uint16_t)((resp[1] << 8) | resp[2]);
    }
    return true;
}

bool mx_master_set_dpi(hid_endpoint_t *ep, uint8_t dev_idx, uint16_t dpi) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_ADJUSTABLE_DPI, &feat_idx)) {
        return false;
    }
    uint8_t params[3] = {
        0x00, /* sensor 0 */
        (uint8_t)((dpi >> 8) & 0xFF),
        (uint8_t)(dpi & 0xFF),
    };
    /* func 0x03: setSensorDpi */
    return hidpp20_request(ep, dev_idx, feat_idx, 0x03, params, 3, NULL, 0);
}

smartshift_state_t mx_master_get_smartshift(hid_endpoint_t *ep, uint8_t dev_idx) {
    smartshift_state_t st = {0};
    uint8_t feat_idx = 0;
    uint8_t resp[16] = {0};

    /* Try SmartShift Enhanced (0x2111) first (MX Master 3S) */
    if (hidpp_get_feature_index(ep, dev_idx, FEAT_SMARTSHIFT_ENHANCED, &feat_idx)) {
        if (hidpp20_request(ep, dev_idx, feat_idx, 0x01, NULL, 0, resp, sizeof(resp))) {
            st.supported = true;
            st.enhanced = true;
            st.wheel_mode = resp[0];
            st.auto_disengage = resp[1];
            st.torque = resp[2];
            return st;
        }
    }

    /* Fallback: SmartShift (0x2110) (MX Master 2S / 3) */
    if (hidpp_get_feature_index(ep, dev_idx, FEAT_SMARTSHIFT, &feat_idx)) {
        if (hidpp20_request(ep, dev_idx, feat_idx, 0x00, NULL, 0, resp, sizeof(resp))) {
            st.supported = true;
            st.enhanced = false;
            st.wheel_mode = resp[0];
            st.auto_disengage = resp[1];
            return st;
        }
    }
    return st;
}

bool mx_master_set_smartshift(hid_endpoint_t *ep, uint8_t dev_idx,
                              uint8_t wheel_mode, uint8_t auto_disengage,
                              uint8_t torque) {
    uint8_t feat_idx = 0;

    if (hidpp_get_feature_index(ep, dev_idx, FEAT_SMARTSHIFT_ENHANCED, &feat_idx)) {
        uint8_t params[3] = {wheel_mode, auto_disengage, torque};
        return hidpp20_request(ep, dev_idx, feat_idx, 0x02, params, 3, NULL, 0);
    }

    if (hidpp_get_feature_index(ep, dev_idx, FEAT_SMARTSHIFT, &feat_idx)) {
        uint8_t params[3] = {wheel_mode, auto_disengage, auto_disengage};
        return hidpp20_request(ep, dev_idx, feat_idx, 0x01, params, 3, NULL, 0);
    }
    return false;
}

hires_wheel_state_t mx_master_get_hires_wheel(hid_endpoint_t *ep, uint8_t dev_idx) {
    hires_wheel_state_t st = {0};
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_HIRES_WHEEL, &feat_idx)) {
        return st;
    }
    uint8_t resp[16] = {0};
    /* func 0x01: getWheelMode */
    if (!hidpp20_request(ep, dev_idx, feat_idx, 0x01, NULL, 0, resp, sizeof(resp))) {
        return st;
    }
    st.supported = true;
    st.divert = (resp[0] & 0x01) != 0;
    st.hires  = (resp[0] & 0x02) != 0;
    st.invert = (resp[0] & 0x04) != 0;
    return st;
}

bool mx_master_set_hires_wheel(hid_endpoint_t *ep, uint8_t dev_idx,
                               bool hires, bool invert, bool divert) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_HIRES_WHEEL, &feat_idx)) {
        return false;
    }
    uint8_t flags = (uint8_t)((divert ? 0x01 : 0x00) |
                              (hires  ? 0x02 : 0x00) |
                              (invert ? 0x04 : 0x00));
    /* func 0x02: setWheelMode */
    return hidpp20_request(ep, dev_idx, feat_idx, 0x02, &flags, 1, NULL, 0);
}

bool mx_master_set_thumbwheel(hid_endpoint_t *ep, uint8_t dev_idx,
                              bool invert, bool divert) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_THUMBWHEEL, &feat_idx)) {
        return false;
    }
    uint8_t params[2] = {
        divert ? 0x01 : 0x00,
        invert ? 0x01 : 0x00,
    };
    /* func 0x02: setThumbwheelReporting */
    return hidpp20_request(ep, dev_idx, feat_idx, 0x02, params, 2, NULL, 0);
}

bool mx_device_set_host(hid_endpoint_t *ep, uint8_t dev_idx, uint8_t host_idx) {
    uint8_t feat_idx = 0;
    if (!hidpp_get_feature_index(ep, dev_idx, FEAT_CHANGE_HOST, &feat_idx)) {
        return false;
    }
    /* func 0x01: setCurrentHost (0-based host index) */
    return hidpp20_request(ep, dev_idx, feat_idx, 0x01, &host_idx, 1, NULL, 0);
}
