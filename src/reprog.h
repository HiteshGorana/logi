#ifndef REPROG_H
#define REPROG_H

#include "config.h"
#include "hid_transport.h"
#include <stdbool.h>
#include <stdint.h>

/* Standard MX Master Control IDs (CIDs) */
#define CID_MIDDLE_BTN  0x0052
#define CID_BACK_BTN    0x0053
#define CID_FORWARD_BTN 0x0056
#define CID_GESTURE_BTN 0x00C3
#define CID_MODE_SHIFT  0x00C4

typedef struct {
    uint16_t cid;
    char action[128];
} reprog_key_binding_t;

typedef struct {
    hid_endpoint_t *ep;
    uint8_t dev_idx;
    uint8_t reprog_feat_idx;
    uint8_t thumb_feat_idx;
    bool gesture_active;
    int32_t dx;
    int32_t dy;
    int32_t thumb_accum;
    uint16_t prev_cids[4];
    uint16_t diverted_cids[32];
    size_t diverted_count;
    reprog_key_binding_t key_bindings[MAX_KEY_REMAPS];
    size_t key_binding_count;
    bool thumb_diverted;
    logid_config_t cfg;
} reprog_state_t;

/* Divert or un-divert a single CID via ReprogControlsV4 (0x1B04). */
bool reprog_set_divert(hid_endpoint_t *ep, uint8_t dev_idx,
                       uint16_t cid, bool divert, bool raw_xy);

/* Initialize state and divert all configured buttons/gestures on a device. */
bool reprog_setup(reprog_state_t *st, hid_endpoint_t *ep,
                  uint8_t dev_idx, const logid_config_t *cfg);

/* Restore all diverted buttons and thumbwheel back to native hardware reporting. */
void reprog_teardown(reprog_state_t *st);

/* Handle an incoming unsolicited HID++ 2.0 event report. */
void reprog_on_report(reprog_state_t *st, const uint8_t *report, size_t len);

#endif /* REPROG_H */
