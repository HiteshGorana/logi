#ifndef HID_TRANSPORT_H
#define HID_TRANSPORT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define LOGI_VID            0x046D
#define LOGI_PID_BOLT       0xC548
#define LOGI_PID_UNIFYING_1 0xC52B
#define LOGI_PID_UNIFYING_2 0xC532

#define HIDPP_REPORT_SHORT  0x10
#define HIDPP_REPORT_LONG   0x11
#define HIDPP_SHORT_LEN     7
#define HIDPP_LONG_LEN      20

#define HIDPP_DEV_DIRECT    0xFF

typedef enum {
    TRANSPORT_DIRECT = 0,
    TRANSPORT_BOLT,
    TRANSPORT_UNIFYING,
} transport_kind_t;

typedef struct hid_endpoint hid_endpoint_t;

typedef struct {
    uint16_t vendor_id;
    uint16_t product_id;
    uint32_t usage_page;
    uint32_t usage;
    transport_kind_t kind;
    char product_name[128];
    char transport_name[32];
} hid_endpoint_info_t;

/* Enumerate and open all Logitech HID++ endpoints (USB/BT/Bolt/Unifying).
 * Returns count of opened endpoints (up to max_endpoints). */
size_t hid_transport_open_all(hid_endpoint_t **out_endpoints, size_t max_endpoints);

/* Close and free an endpoint. */
void hid_transport_close(hid_endpoint_t *ep);

/* Get metadata for an opened endpoint. */
const hid_endpoint_info_t *hid_transport_info(const hid_endpoint_t *ep);

/* Send a raw HID++ report (tx[0] must be 0x10 or 0x11). */
bool hid_transport_send(hid_endpoint_t *ep, const uint8_t *tx, size_t tx_len);

/* Send a HID++ 2.0 request and wait for the matching reply (matching dev_idx,
 * feat_idx, and sw_id, or a HID++ error frame for that dev_idx).
 * Returns length of received report (>0) or 0 on timeout/error. */
size_t hid_transport_exchange(hid_endpoint_t *ep,
                              const uint8_t *tx, size_t tx_len,
                              uint8_t *rx, size_t rx_cap,
                              int timeout_ms);

/* Register a callback for unsolicited HID++ 2.0 event notifications (sw_id == 0). */
typedef void (*hid_event_cb_t)(void *ctx, const uint8_t *report, size_t len);
void hid_transport_set_event_callback(hid_endpoint_t *ep, hid_event_cb_t cb, void *ctx);

#endif /* HID_TRANSPORT_H */
