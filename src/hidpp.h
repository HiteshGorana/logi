#ifndef HIDPP_H
#define HIDPP_H

#include "hid_transport.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* Well-known HID++ 2.0 Feature IDs */
#define FEAT_ROOT                  0x0000
#define FEAT_FEATURE_SET           0x0001
#define FEAT_DEVICE_INFO           0x0003
#define FEAT_DEVICE_NAME           0x0005
#define FEAT_BATTERY_STATUS        0x1000
#define FEAT_BATTERY_VOLTAGE       0x1001
#define FEAT_UNIFIED_BATTERY       0x1004
#define FEAT_CHANGE_HOST           0x1814
#define FEAT_HOSTS_INFO            0x1815
#define FEAT_BACKLIGHT_V2          0x1982
#define FEAT_BACKLIGHT_V3          0x1983
#define FEAT_REPROG_CONTROLS_V4    0x1B04
#define FEAT_SMARTSHIFT            0x2110
#define FEAT_SMARTSHIFT_ENHANCED   0x2111
#define FEAT_HIRES_WHEEL           0x2121
#define FEAT_THUMBWHEEL            0x2150
#define FEAT_ADJUSTABLE_DPI        0x2201
#define FEAT_FN_INVERSION          0x40A0
#define FEAT_NEW_FN_INVERSION      0x40A2
#define FEAT_K375S_FN_INVERSION    0x40A3
#define FEAT_DISABLE_KEYS          0x4521
#define FEAT_MULTI_PLATFORM        0x4531

#define HIDPP_SW_ID 0x0A /* Software ID nibble (1..15) */

typedef struct {
    uint8_t index;
    uint16_t id;
    uint8_t type;
    uint8_t version;
} hidpp_feature_t;

typedef struct {
    bool present;
    uint8_t level;    /* 0..100 */
    bool charging;
} hidpp_battery_t;

/* Send a HID++ 2.0 long-report request and receive reply.
 * Returns true if a non-error reply was received. */
bool hidpp20_request(hid_endpoint_t *ep, uint8_t dev_idx,
                     uint8_t feat_idx, uint8_t func_id,
                     const uint8_t *params, size_t params_len,
                     uint8_t *out_params, size_t out_cap);

/* Ping device via Root (0x0000) func 0x01. Returns true if HID++ 2.0+. */
bool hidpp_ping(hid_endpoint_t *ep, uint8_t dev_idx,
                uint8_t *ver_major, uint8_t *ver_minor);

/* Resolve feature ID -> feature index via Root (0x0000) func 0x00. */
bool hidpp_get_feature_index(hid_endpoint_t *ep, uint8_t dev_idx,
                             uint16_t feature_id, uint8_t *out_index);

/* Enumerate all features via FeatureSet (0x0001). Returns count. */
size_t hidpp_enumerate_features(hid_endpoint_t *ep, uint8_t dev_idx,
                                hidpp_feature_t *out, size_t max_features);

/* Query device marketing name & type via DeviceName (0x0005). */
bool hidpp_get_device_name(hid_endpoint_t *ep, uint8_t dev_idx,
                           char *name_buf, size_t name_cap,
                           uint8_t *out_type);

/* Query battery via UnifiedBattery (0x1004) or BatteryStatus (0x1000). */
hidpp_battery_t hidpp_get_battery(hid_endpoint_t *ep, uint8_t dev_idx);

/* Human-readable name for a HID++ 2.0 feature ID. */
const char *hidpp_feature_name(uint16_t feature_id);
const char *hidpp_device_type_name(uint8_t dev_type);

#endif /* HIDPP_H */
