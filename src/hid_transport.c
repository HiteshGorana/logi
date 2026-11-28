#include "hid_transport.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/hid/IOHIDDevice.h>
#include <IOKit/hid/IOHIDKeys.h>
#include <IOKit/hid/IOHIDManager.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

#define RX_RING_SIZE 64
#define MAX_REPORT_LEN 64

typedef struct {
    uint8_t data[MAX_REPORT_LEN];
    size_t len;
} rx_packet_t;

struct hid_endpoint {
    IOHIDDeviceRef device;
    hid_endpoint_info_t info;

    uint8_t cb_buf[MAX_REPORT_LEN];

    pthread_t thread;
    CFRunLoopRef runloop;
    pthread_mutex_t lock;
    pthread_cond_t cond;
    bool running;
    bool ready;

    rx_packet_t ring[RX_RING_SIZE];
    size_t ring_head;
    size_t ring_tail;

    hid_event_cb_t event_cb;
    void *event_ctx;
};

static uint32_t get_int_prop(IOHIDDeviceRef dev, CFStringRef key) {
    CFTypeRef ref = IOHIDDeviceGetProperty(dev, key);
    if (!ref || CFGetTypeID(ref) != CFNumberGetTypeID()) return 0;
    int32_t val = 0;
    CFNumberGetValue((CFNumberRef)ref, kCFNumberSInt32Type, &val);
    return (uint32_t)val;
}

static void get_str_prop(IOHIDDeviceRef dev, CFStringRef key, char *buf, size_t cap) {
    buf[0] = '\0';
    CFTypeRef ref = IOHIDDeviceGetProperty(dev, key);
    if (!ref || CFGetTypeID(ref) != CFStringGetTypeID()) return;
    CFStringGetCString((CFStringRef)ref, buf, (CFIndex)cap, kCFStringEncodingUTF8);
}

static bool is_hidpp_usage_page(uint32_t up) {
    /* 0xFF00 = standard Logitech HID++ vendor page (USB/Bolt/Unifying)
     * 0xFF43 = Logitech BLE HID++ vendor page */
    return (up == 0xFF00 || up == 0xFF43);
}

static bool device_has_hidpp_usage(IOHIDDeviceRef dev, uint32_t *out_up, uint32_t *out_usage) {
    uint32_t up = get_int_prop(dev, CFSTR(kIOHIDPrimaryUsagePageKey));
    uint32_t usage = get_int_prop(dev, CFSTR(kIOHIDPrimaryUsageKey));
    if (is_hidpp_usage_page(up)) {
        *out_up = up;
        *out_usage = usage;
        return true;
    }

    /* On macOS BLE (e.g. MX Master 2S / 3S / MX Keys over Bluetooth),
     * PrimaryUsagePage is often 0x01 (Generic Desktop) while 0xFF43 / 0xFF00
     * appears in DeviceUsagePairs. */
    CFTypeRef pairs_ref = IOHIDDeviceGetProperty(dev, CFSTR(kIOHIDDeviceUsagePairsKey));
    if (pairs_ref && CFGetTypeID(pairs_ref) == CFArrayGetTypeID()) {
        CFArrayRef pairs = (CFArrayRef)pairs_ref;
        CFIndex count = CFArrayGetCount(pairs);
        for (CFIndex i = 0; i < count; i++) {
            CFTypeRef item = CFArrayGetValueAtIndex(pairs, i);
            if (!item || CFGetTypeID(item) != CFDictionaryGetTypeID()) continue;
            CFDictionaryRef dict = (CFDictionaryRef)item;
            CFNumberRef up_num = CFDictionaryGetValue(dict, CFSTR(kIOHIDDeviceUsagePageKey));
            CFNumberRef u_num = CFDictionaryGetValue(dict, CFSTR(kIOHIDDeviceUsageKey));
            int32_t p_up = 0, p_u = 0;
            if (up_num && CFGetTypeID(up_num) == CFNumberGetTypeID()) {
                CFNumberGetValue(up_num, kCFNumberSInt32Type, &p_up);
            }
            if (u_num && CFGetTypeID(u_num) == CFNumberGetTypeID()) {
                CFNumberGetValue(u_num, kCFNumberSInt32Type, &p_u);
            }
            if (is_hidpp_usage_page((uint32_t)p_up)) {
                *out_up = (uint32_t)p_up;
                *out_usage = (uint32_t)p_u;
                return true;
            }
        }
    }
    return false;
}

static void input_report_cb(void *context,
                            IOReturn result,
                            void *sender,
                            IOHIDReportType type,
                            uint32_t report_id,
                            uint8_t *report,
                            CFIndex report_len) {
    (void)sender;
    (void)type;
    (void)report_id;
    if (result != kIOReturnSuccess || !report || report_len <= 0) return;

    hid_endpoint_t *ep = (hid_endpoint_t *)context;
    size_t len = (size_t)report_len;
    if (len > MAX_REPORT_LEN) len = MAX_REPORT_LEN;

    /* Dispatch unsolicited HID++ 2.0 notifications (sw_id == 0) immediately */
    if (len >= 4 && (report[0] == HIDPP_REPORT_SHORT || report[0] == HIDPP_REPORT_LONG) &&
        report[2] != 0xFF && report[2] != 0x8F && (report[3] & 0x0F) == 0) {
        pthread_mutex_lock(&ep->lock);
        hid_event_cb_t cb = ep->event_cb;
        void *cb_ctx = ep->event_ctx;
        pthread_mutex_unlock(&ep->lock);
        if (cb) {
            cb(cb_ctx, report, len);
            return;
        }
    }

    pthread_mutex_lock(&ep->lock);
    size_t next = (ep->ring_head + 1) % RX_RING_SIZE;
    if (next == ep->ring_tail) {
        /* Drop oldest on overflow */
        ep->ring_tail = (ep->ring_tail + 1) % RX_RING_SIZE;
    }
    memcpy(ep->ring[ep->ring_head].data, report, len);
    ep->ring[ep->ring_head].len = len;
    ep->ring_head = next;
    pthread_cond_broadcast(&ep->cond);
    pthread_mutex_unlock(&ep->lock);
}

static void *runloop_thread(void *arg) {
    hid_endpoint_t *ep = (hid_endpoint_t *)arg;

    pthread_mutex_lock(&ep->lock);
    ep->runloop = CFRunLoopGetCurrent();
    CFRetain(ep->runloop);
    IOHIDDeviceScheduleWithRunLoop(ep->device, ep->runloop, kCFRunLoopDefaultMode);
    IOHIDDeviceRegisterInputReportCallback(ep->device, ep->cb_buf, sizeof(ep->cb_buf),
                                           input_report_cb, ep);
    ep->ready = true;
    pthread_cond_broadcast(&ep->cond);
    pthread_mutex_unlock(&ep->lock);

    CFRunLoopRun();

    IOHIDDeviceUnscheduleFromRunLoop(ep->device, ep->runloop, kCFRunLoopDefaultMode);
    CFRelease(ep->runloop);
    ep->runloop = NULL;
    return NULL;
}

static hid_endpoint_t *open_endpoint(IOHIDDeviceRef dev) {
    uint32_t vid = get_int_prop(dev, CFSTR(kIOHIDVendorIDKey));
    if (vid != LOGI_VID) return NULL;

    uint32_t up = 0, usage = 0;
    if (!device_has_hidpp_usage(dev, &up, &usage)) return NULL;

    /* On USB/Bolt/Unifying, usage 0x01 (short) or 0x02 (long) are HID++ collections;
     * on BLE (0xFF43), usage is typically 0x0202. */
    if (up == 0xFF00 && usage != 0x02 && usage != 0x01) return NULL;

    io_service_t service = IOHIDDeviceGetService(dev);
    if (service == IO_OBJECT_NULL) return NULL;

    IOHIDDeviceRef owned_dev = IOHIDDeviceCreate(kCFAllocatorDefault, service);
    if (!owned_dev) return NULL;

    IOReturn ret = IOHIDDeviceOpen(owned_dev, kIOHIDOptionsTypeNone);
    if (ret != kIOReturnSuccess) {
        char name[128];
        get_str_prop(owned_dev, CFSTR(kIOHIDProductKey), name, sizeof(name));
        fprintf(stderr, "warn: IOHIDDeviceOpen('%s') failed: 0x%08X%s\n",
                name, ret,
                ret == kIOReturnNotPermitted ? " (grant Input Monitoring permission)" : "");
        CFRelease(owned_dev);
        return NULL;
    }

    hid_endpoint_t *ep = calloc(1, sizeof(*ep));
    if (!ep) {
        IOHIDDeviceClose(owned_dev, kIOHIDOptionsTypeNone);
        CFRelease(owned_dev);
        return NULL;
    }

    ep->device = owned_dev;
    ep->info.vendor_id = (uint16_t)vid;
    ep->info.product_id = (uint16_t)get_int_prop(dev, CFSTR(kIOHIDProductIDKey));
    ep->info.usage_page = up;
    ep->info.usage = usage;
    get_str_prop(dev, CFSTR(kIOHIDProductKey), ep->info.product_name, sizeof(ep->info.product_name));
    get_str_prop(dev, CFSTR(kIOHIDTransportKey), ep->info.transport_name, sizeof(ep->info.transport_name));

    if (ep->info.product_id == LOGI_PID_BOLT) {
        ep->info.kind = TRANSPORT_BOLT;
    } else if (ep->info.product_id == LOGI_PID_UNIFYING_1 ||
               ep->info.product_id == LOGI_PID_UNIFYING_2) {
        ep->info.kind = TRANSPORT_UNIFYING;
    } else {
        ep->info.kind = TRANSPORT_DIRECT;
    }

    pthread_mutex_init(&ep->lock, NULL);
    pthread_cond_init(&ep->cond, NULL);
    ep->running = true;

    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 128 * 1024);
    int rc = pthread_create(&ep->thread, &attr, runloop_thread, ep);
    pthread_attr_destroy(&attr);
    if (rc != 0) {
        IOHIDDeviceClose(ep->device, kIOHIDOptionsTypeNone);
        CFRelease(ep->device);
        pthread_mutex_destroy(&ep->lock);
        pthread_cond_destroy(&ep->cond);
        free(ep);
        return NULL;
    }

    pthread_mutex_lock(&ep->lock);
    while (!ep->ready) {
        pthread_cond_wait(&ep->cond, &ep->lock);
    }
    pthread_mutex_unlock(&ep->lock);

    return ep;
}

size_t hid_transport_open_all(hid_endpoint_t **out_endpoints, size_t max_endpoints) {
    IOHIDManagerRef mgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    if (!mgr) return 0;

    int32_t vid = LOGI_VID;
    CFNumberRef vid_num = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &vid);
    CFStringRef key = CFSTR(kIOHIDVendorIDKey);
    CFDictionaryRef match = CFDictionaryCreate(
        kCFAllocatorDefault,
        (const void **)&key,
        (const void **)&vid_num,
        1,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks);
    CFRelease(vid_num);

    IOHIDManagerSetDeviceMatching(mgr, match);
    CFRelease(match);

    if (IOHIDManagerOpen(mgr, kIOHIDOptionsTypeNone) != kIOReturnSuccess) {
        CFRelease(mgr);
        return 0;
    }

    CFSetRef dev_set = IOHIDManagerCopyDevices(mgr);
    size_t count = 0;

    if (dev_set) {
        CFIndex n = CFSetGetCount(dev_set);
        IOHIDDeviceRef *devs = calloc((size_t)n, sizeof(IOHIDDeviceRef));
        if (devs) {
            CFSetGetValues(dev_set, (const void **)devs);
            /* First pass: prefer usage 0x02 (long HID++) or BLE 0xFF43 */
            for (CFIndex i = 0; i < n && count < max_endpoints; i++) {
                uint32_t up = 0, usage = 0;
                if (!device_has_hidpp_usage(devs[i], &up, &usage)) continue;
                if (up == 0xFF00 && usage == 0x01) continue; /* skip short-only if long exists */
                hid_endpoint_t *ep = open_endpoint(devs[i]);
                if (ep) out_endpoints[count++] = ep;
            }
            free(devs);
        }
        CFRelease(dev_set);
    }

    IOHIDManagerClose(mgr, kIOHIDOptionsTypeNone);
    CFRelease(mgr);
    return count;
}

void hid_transport_close(hid_endpoint_t *ep) {
    if (!ep) return;
    pthread_mutex_lock(&ep->lock);
    ep->running = false;
    if (ep->runloop) CFRunLoopStop(ep->runloop);
    pthread_mutex_unlock(&ep->lock);

    pthread_join(ep->thread, NULL);
    IOHIDDeviceClose(ep->device, kIOHIDOptionsTypeNone);
    CFRelease(ep->device);
    pthread_mutex_destroy(&ep->lock);
    pthread_cond_destroy(&ep->cond);
    free(ep);
}

const hid_endpoint_info_t *hid_transport_info(const hid_endpoint_t *ep) {
    return ep ? &ep->info : NULL;
}

bool hid_transport_send(hid_endpoint_t *ep, const uint8_t *tx, size_t tx_len) {
    if (!ep || !tx || tx_len < 2) return false;
    IOReturn ret = IOHIDDeviceSetReport(ep->device, kIOHIDReportTypeOutput,
                                        tx[0], tx, (CFIndex)tx_len);
    if (ret != kIOReturnSuccess) {
        fprintf(stderr, "warn: IOHIDDeviceSetReport(id=0x%02X, len=%zu) failed: 0x%08X\n",
                tx[0], tx_len, ret);
        return false;
    }
    return true;
}

static bool matches_reply(const uint8_t *tx, const uint8_t *rx, size_t rx_len) {
    if (rx_len < 5) return false;
    if (rx[0] != HIDPP_REPORT_SHORT && rx[0] != HIDPP_REPORT_LONG) return false;
    if (rx[1] != tx[1]) return false; /* dev_idx */

    /* HID++ 1.0 error (0x8F) or HID++ 2.0 error (0xFF) */
    if (rx[2] == 0x8F || rx[2] == 0xFF) {
        return (rx[3] == tx[2] && rx[4] == tx[3]);
    }
    /* Normal HID++ 2.0 reply: same feature index and same func|sw_id byte */
    return (rx[2] == tx[2] && rx[3] == tx[3]);
}

size_t hid_transport_exchange(hid_endpoint_t *ep,
                              const uint8_t *tx, size_t tx_len,
                              uint8_t *rx, size_t rx_cap,
                              int timeout_ms) {
    if (!ep || !tx || tx_len < 4) return 0;

    /* Flush stale queued packets before sending */
    pthread_mutex_lock(&ep->lock);
    ep->ring_tail = ep->ring_head;
    pthread_mutex_unlock(&ep->lock);

    if (!hid_transport_send(ep, tx, tx_len)) return 0;

    struct timeval now;
    gettimeofday(&now, NULL);
    struct timespec deadline;
    deadline.tv_sec = now.tv_sec + (timeout_ms / 1000);
    deadline.tv_nsec = (now.tv_usec * 1000) + ((long)(timeout_ms % 1000) * 1000000L);
    if (deadline.tv_nsec >= 1000000000L) {
        deadline.tv_sec += 1;
        deadline.tv_nsec -= 1000000000L;
    }

    size_t result_len = 0;
    pthread_mutex_lock(&ep->lock);
    while (ep->running) {
        while (ep->ring_tail != ep->ring_head) {
            rx_packet_t pkt = ep->ring[ep->ring_tail];
            ep->ring_tail = (ep->ring_tail + 1) % RX_RING_SIZE;
            if (matches_reply(tx, pkt.data, pkt.len)) {
                result_len = pkt.len < rx_cap ? pkt.len : rx_cap;
                memcpy(rx, pkt.data, result_len);
                pthread_mutex_unlock(&ep->lock);
                return result_len;
            }
        }
        int rc = pthread_cond_timedwait(&ep->cond, &ep->lock, &deadline);
        if (rc != 0) break;
    }
    pthread_mutex_unlock(&ep->lock);
    return 0;
}

void hid_transport_set_event_callback(hid_endpoint_t *ep, hid_event_cb_t cb, void *ctx) {
    if (!ep) return;
    pthread_mutex_lock(&ep->lock);
    ep->event_cb = cb;
    ep->event_ctx = ctx;
    pthread_mutex_unlock(&ep->lock);
}
