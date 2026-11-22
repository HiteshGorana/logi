#ifndef MX_KEYS_H
#define MX_KEYS_H

#include "hid_transport.h"
#include <stdbool.h>
#include <stdint.h>

/* Set Fn-lock (true = standard F1-F12, false = media keys).
 * Supports 0x40A3 (K375s/MX Keys), 0x40A2, and 0x40A0. */
bool mx_keys_set_fn_lock(hid_endpoint_t *ep, uint8_t dev_idx, bool fn_inverted);

/* Set keyboard backlight (0x1982 BacklightV2 or 0x1983 BacklightV3).
 * level: 0..7 (0 = off when enabled=false). */
bool mx_keys_set_backlight(hid_endpoint_t *ep, uint8_t dev_idx,
                           bool enabled, uint8_t level);

/* Set OS layout via MultiPlatform (0x4531).
 * host_idx: 0xFF for current host; os_index: 0=macOS/iOS, 1=Windows/Linux (device-dependent). */
bool mx_keys_set_os_layout(hid_endpoint_t *ep, uint8_t dev_idx, uint8_t os_index);

/* Disable specific keys via DisableKeys (0x4521).
 * mask: bit0=CapsLock, bit1=NumLock, bit2=ScrollLock, bit3=Insert, bit4=Win. */
bool mx_keys_set_disabled_keys(hid_endpoint_t *ep, uint8_t dev_idx, uint8_t mask);

#endif /* MX_KEYS_H */
