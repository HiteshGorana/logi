#ifndef MX_MASTER_H
#define MX_MASTER_H

#include "hid_transport.h"
#include <stdbool.h>
#include <stdint.h>

typedef enum {
    WHEEL_MODE_FREESPIN = 1,
    WHEEL_MODE_RATCHET  = 2,
} smartshift_mode_t;

typedef struct {
    bool supported;
    bool enhanced;
    uint8_t wheel_mode;      /* 1 = freespin, 2 = ratchet */
    uint8_t auto_disengage;  /* 1..254 = sensitivity, 255 = off */
    uint8_t torque;          /* 0..100 (enhanced only) */
} smartshift_state_t;

typedef struct {
    bool supported;
    bool hires;
    bool invert;
    bool divert;
} hires_wheel_state_t;

bool mx_master_get_dpi(hid_endpoint_t *ep, uint8_t dev_idx, uint16_t *out_dpi);
bool mx_master_set_dpi(hid_endpoint_t *ep, uint8_t dev_idx, uint16_t dpi);

smartshift_state_t mx_master_get_smartshift(hid_endpoint_t *ep, uint8_t dev_idx);
bool mx_master_set_smartshift(hid_endpoint_t *ep, uint8_t dev_idx,
                              uint8_t wheel_mode, uint8_t auto_disengage,
                              uint8_t torque);

hires_wheel_state_t mx_master_get_hires_wheel(hid_endpoint_t *ep, uint8_t dev_idx);
bool mx_master_set_hires_wheel(hid_endpoint_t *ep, uint8_t dev_idx,
                               bool hires, bool invert, bool divert);

bool mx_master_set_thumbwheel(hid_endpoint_t *ep, uint8_t dev_idx,
                              bool invert, bool divert);

bool mx_device_set_host(hid_endpoint_t *ep, uint8_t dev_idx, uint8_t host_idx);

#endif /* MX_MASTER_H */
