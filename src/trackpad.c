#include "trackpad.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Apple MultitouchSupport.framework private C structures */
typedef struct {
    float x;
    float y;
} mt_point_t;

typedef struct {
    mt_point_t pos;
    mt_point_t vel;
} mt_readout_t;

typedef struct {
    int frame;
    double timestamp;
    int identifier;
    int state;      /* 1..2=hover, 3=making, 4=touching, 5..7=leaving */
    int finger_id;
    int hand_id;
    mt_readout_t normalized;
    float size;
    int zero1;
    float angle;
    float major_axis;
    float minor_axis;
    mt_readout_t mm;
    int zero2[2];
    float density;
} mt_touch_t;

typedef void *mt_device_ref_t;
typedef int (*mt_contact_cb_t)(mt_device_ref_t dev, mt_touch_t *touches, int count,
                               double timestamp, int frame, void *refcon);

typedef CFArrayRef (*mt_create_list_fn)(void);
typedef void (*mt_register_cb_fn)(mt_device_ref_t, mt_contact_cb_t, void *);
typedef void (*mt_unregister_cb_fn)(mt_device_ref_t, mt_contact_cb_t);
typedef void (*mt_start_fn)(mt_device_ref_t, int);
typedef void (*mt_stop_fn)(mt_device_ref_t);

static const trackpad_meta_t k_meta[TP_COUNT] = {
    [TP_NONE]                      = { TP_NONE,                      "none",                      "None",       "Unassigned" },
    /* One Touch */
    [TP_TAP_1_TOP_LEFT]            = { TP_TAP_1_TOP_LEFT,            "tap_1_top_left",            "One Touch",  "Tap 1 finger in top-left corner" },
    [TP_TAP_1_TOP_RIGHT]           = { TP_TAP_1_TOP_RIGHT,           "tap_1_top_right",           "One Touch",  "Tap 1 finger in top-right corner" },
    [TP_TAP_1_BOTTOM_LEFT]         = { TP_TAP_1_BOTTOM_LEFT,         "tap_1_bottom_left",         "One Touch",  "Tap 1 finger in bottom-left corner" },
    [TP_TAP_1_BOTTOM_RIGHT]        = { TP_TAP_1_BOTTOM_RIGHT,        "tap_1_bottom_right",        "One Touch",  "Tap 1 finger in bottom-right corner" },
    [TP_CLICK_1_TOP_LEFT]          = { TP_CLICK_1_TOP_LEFT,          "click_1_top_left",          "One Touch",  "Click 1 finger in top-left corner" },
    [TP_CLICK_1_TOP_RIGHT]         = { TP_CLICK_1_TOP_RIGHT,         "click_1_top_right",         "One Touch",  "Click 1 finger in top-right corner" },
    [TP_CLICK_1_BOTTOM_LEFT]       = { TP_CLICK_1_BOTTOM_LEFT,       "click_1_bottom_left",       "One Touch",  "Click 1 finger in bottom-left corner" },
    [TP_CLICK_1_BOTTOM_RIGHT]      = { TP_CLICK_1_BOTTOM_RIGHT,      "click_1_bottom_right",      "One Touch",  "Click 1 finger in bottom-right corner" },
    /* Two Touch */
    [TP_SWIPE_2_LEFT_EDGE]         = { TP_SWIPE_2_LEFT_EDGE,         "swipe_2_left_edge",         "Two Touch",  "Swipe 2 fingers from left trackpad edge" },
    [TP_REST_1_TAP_1_LEFT]         = { TP_REST_1_TAP_1_LEFT,         "rest_1_tap_1_left",         "Two Touch",  "Rest 1 finger, tap 1 to the left" },
    [TP_REST_1_TAP_1_RIGHT]        = { TP_REST_1_TAP_1_RIGHT,        "rest_1_tap_1_right",        "Two Touch",  "Rest 1 finger, tap 1 to the right" },
    [TP_REST_1_TAP_1_NEAR_LEFT]    = { TP_REST_1_TAP_1_NEAR_LEFT,    "rest_1_tap_1_near_left",    "Two Touch",  "Rest 1 finger, tap 1 near left" },
    [TP_REST_1_TAP_1_NEAR_RIGHT]   = { TP_REST_1_TAP_1_NEAR_RIGHT,   "rest_1_tap_1_near_right",   "Two Touch",  "Rest 1 finger, tap 1 near right" },
    [TP_REST_1_SWIPE_1_DOWN_LEFT]  = { TP_REST_1_SWIPE_1_DOWN_LEFT,  "rest_1_swipe_1_down_left",  "Two Touch",  "Rest 1, swipe 1 down on left" },
    [TP_REST_1_SWIPE_1_UP_LEFT]    = { TP_REST_1_SWIPE_1_UP_LEFT,    "rest_1_swipe_1_up_left",    "Two Touch",  "Rest 1, swipe 1 up on left" },
    [TP_REST_1_SWIPE_1_DOWN_RIGHT] = { TP_REST_1_SWIPE_1_DOWN_RIGHT, "rest_1_swipe_1_down_right", "Two Touch",  "Rest 1, swipe 1 down on right" },
    [TP_REST_1_SWIPE_1_UP_RIGHT]   = { TP_REST_1_SWIPE_1_UP_RIGHT,   "rest_1_swipe_1_up_right",   "Two Touch",  "Rest 1, swipe 1 up on right" },
    /* Three Touch */
    [TP_CLICK_3]                   = { TP_CLICK_3,                   "click_3",                   "Three Touch","Click with 3 fingers (default: middle_click)" },
    [TP_TAP_3]                     = { TP_TAP_3,                     "tap_3",                     "Three Touch","Tap with 3 fingers" },
    [TP_REST_2_TAP_1_BETWEEN]      = { TP_REST_2_TAP_1_BETWEEN,      "rest_2_tap_1_between",      "Three Touch","Rest 2 fingers, tap 1 between" },
    [TP_REST_2_TAP_1_LEFT]         = { TP_REST_2_TAP_1_LEFT,         "rest_2_tap_1_left",         "Three Touch","Rest 2 fingers, tap 1 to the left" },
    [TP_REST_2_TAP_1_RIGHT]        = { TP_REST_2_TAP_1_RIGHT,        "rest_2_tap_1_right",        "Three Touch","Rest 2 fingers, tap 1 to the right" },
    [TP_REST_1_SWIPE_2_DOWN_LEFT]  = { TP_REST_1_SWIPE_2_DOWN_LEFT,  "rest_1_swipe_2_down_left",  "Three Touch","Rest 1, swipe 2 down to the left" },
    [TP_REST_1_SWIPE_2_UP_LEFT]    = { TP_REST_1_SWIPE_2_UP_LEFT,    "rest_1_swipe_2_up_left",    "Three Touch","Rest 1, swipe 2 up to the left" },
    [TP_REST_1_SWIPE_2_DOWN_RIGHT] = { TP_REST_1_SWIPE_2_DOWN_RIGHT, "rest_1_swipe_2_down_right", "Three Touch","Rest 1, swipe 2 down to the right" },
    [TP_REST_1_SWIPE_2_UP_RIGHT]   = { TP_REST_1_SWIPE_2_UP_RIGHT,   "rest_1_swipe_2_up_right",   "Three Touch","Rest 1, swipe 2 up to the right" },
    [TP_SWIPE_3_UP]                = { TP_SWIPE_3_UP,                "swipe_3_up",                "Three Touch","Swipe up with 3 fingers" },
    [TP_SWIPE_3_DOWN]              = { TP_SWIPE_3_DOWN,              "swipe_3_down",              "Three Touch","Swipe down with 3 fingers" },
    [TP_SWIPE_3_LEFT]              = { TP_SWIPE_3_LEFT,              "swipe_3_left",              "Three Touch","Swipe left with 3 fingers" },
    [TP_SWIPE_3_RIGHT]             = { TP_SWIPE_3_RIGHT,             "swipe_3_right",             "Three Touch","Swipe right with 3 fingers" },
    [TP_REST_3_KEEP_1]             = { TP_REST_3_KEEP_1,             "rest_3_keep_1",             "Three Touch","Rest 3, lift 2 keeping 1" },
    [TP_REST_3_KEEP_1_UP]          = { TP_REST_3_KEEP_1_UP,          "rest_3_keep_1_up",          "Three Touch","Rest 3, keep 1 and slide up" },
    [TP_REST_3_KEEP_1_DOWN]        = { TP_REST_3_KEEP_1_DOWN,        "rest_3_keep_1_down",        "Three Touch","Rest 3, keep 1 and slide down" },
    [TP_REST_3_KEEP_1_LEFT]        = { TP_REST_3_KEEP_1_LEFT,        "rest_3_keep_1_left",        "Three Touch","Rest 3, keep 1 and slide left" },
    [TP_REST_3_KEEP_1_RIGHT]       = { TP_REST_3_KEEP_1_RIGHT,       "rest_3_keep_1_right",       "Three Touch","Rest 3, keep 1 and slide right" },
    /* Four Touch */
    [TP_CLICK_4]                   = { TP_CLICK_4,                   "click_4",                   "Four Touch", "Click with 4 fingers" },
    [TP_TAP_4]                     = { TP_TAP_4,                     "tap_4",                     "Four Touch", "Tap with 4 fingers" },
    [TP_REST_3_TAP_1_LEFT]         = { TP_REST_3_TAP_1_LEFT,         "rest_3_tap_1_left",         "Four Touch", "Rest 3 fingers, tap 1 to the left" },
    [TP_REST_3_TAP_1_RIGHT]        = { TP_REST_3_TAP_1_RIGHT,        "rest_3_tap_1_right",        "Four Touch", "Rest 3 fingers, tap 1 to the right" },
    [TP_SWIPE_4_UP]                = { TP_SWIPE_4_UP,                "swipe_4_up",                "Four Touch", "Swipe up with 4 fingers" },
    [TP_SWIPE_4_DOWN]              = { TP_SWIPE_4_DOWN,              "swipe_4_down",              "Four Touch", "Swipe down with 4 fingers" },
    [TP_SWIPE_4_LEFT]              = { TP_SWIPE_4_LEFT,              "swipe_4_left",              "Four Touch", "Swipe left with 4 fingers" },
    [TP_SWIPE_4_RIGHT]             = { TP_SWIPE_4_RIGHT,             "swipe_4_right",             "Four Touch", "Swipe right with 4 fingers" },
    [TP_REST_4_KEEP_1]             = { TP_REST_4_KEEP_1,             "rest_4_keep_1",             "Four Touch", "Rest 4, lift 3 keeping 1" },
    [TP_REST_4_KEEP_1_UP]          = { TP_REST_4_KEEP_1_UP,          "rest_4_keep_1_up",          "Four Touch", "Rest 4, keep 1 and slide up" },
    [TP_REST_4_KEEP_1_DOWN]        = { TP_REST_4_KEEP_1_DOWN,        "rest_4_keep_1_down",        "Four Touch", "Rest 4, keep 1 and slide down" },
    [TP_REST_4_KEEP_1_LEFT]        = { TP_REST_4_KEEP_1_LEFT,        "rest_4_keep_1_left",        "Four Touch", "Rest 4, keep 1 and slide left" },
    [TP_REST_4_KEEP_1_RIGHT]       = { TP_REST_4_KEEP_1_RIGHT,       "rest_4_keep_1_right",       "Four Touch", "Rest 4, keep 1 and slide right" },
};

trackpad_gesture_t trackpad_parse_gesture(const char *name) {
    if (!name || !*name) return TP_NONE;
    for (int i = 1; i < TP_COUNT; i++) {
        if (k_meta[i].name && strcasecmp(name, k_meta[i].name) == 0) {
            return (trackpad_gesture_t)i;
        }
    }
    return TP_NONE;
}

const trackpad_meta_t *trackpad_get_meta(trackpad_gesture_t g) {
    if (g < 0 || g >= TP_COUNT) return NULL;
    return &k_meta[g];
}

/* ── Runtime Multitouch state ───────────────────────────────────────────── */
#define MAX_MT_DEVS 4
#define MAX_FINGERS 12

typedef struct {
    int id;
    float start_x, start_y;
    float x, y;
    double start_ts;
    bool active;
} finger_t;

static void *g_mt_handle = NULL;
static mt_device_ref_t g_mt_devs[MAX_MT_DEVS];
static int g_mt_dev_count = 0;
static mt_unregister_cb_fn g_fn_unreg = NULL;
static mt_stop_fn g_fn_stop = NULL;

static pthread_mutex_t g_tp_lock = PTHREAD_MUTEX_INITIALIZER;
static action_kind_t g_bindings[TP_COUNT];
static trackpad_trigger_cb_t g_cb = NULL;
static void *g_cb_ctx = NULL;

/* Live finger snapshot & gesture state machine */
static finger_t g_fingers[MAX_FINGERS];
static int g_active_count = 0;
static int g_peak_count = 0;
static double g_session_start = 0.0;
static float g_centroid_start_x = 0.0f;
static float g_centroid_start_y = 0.0f;
static bool g_swipe_fired = false;
static int g_rest_keep1_from = 0; /* 3 or 4 when resting N and dropped to 1 */
static float g_keep1_start_x = 0.0f, g_keep1_start_y = 0.0f;

static trackpad_gesture_t g_pending_gesture = TP_NONE;
static action_kind_t g_pending_action = ACTION_NONE;

static bool fire_gesture(trackpad_gesture_t g) {
    if (g <= TP_NONE || g >= TP_COUNT) return false;
    action_kind_t act = g_bindings[g];
    if (act == ACTION_NONE || !g_cb) return false;
    g_pending_gesture = g;
    g_pending_action = act;
    return true;
}

static bool has_rest_keep1_binding(int n) {
    if (n == 3) {
        return g_bindings[TP_REST_3_KEEP_1] != ACTION_NONE ||
               g_bindings[TP_REST_3_KEEP_1_UP] != ACTION_NONE ||
               g_bindings[TP_REST_3_KEEP_1_DOWN] != ACTION_NONE ||
               g_bindings[TP_REST_3_KEEP_1_LEFT] != ACTION_NONE ||
               g_bindings[TP_REST_3_KEEP_1_RIGHT] != ACTION_NONE;
    }
    if (n == 4) {
        return g_bindings[TP_REST_4_KEEP_1] != ACTION_NONE ||
               g_bindings[TP_REST_4_KEEP_1_UP] != ACTION_NONE ||
               g_bindings[TP_REST_4_KEEP_1_DOWN] != ACTION_NONE ||
               g_bindings[TP_REST_4_KEEP_1_LEFT] != ACTION_NONE ||
               g_bindings[TP_REST_4_KEEP_1_RIGHT] != ACTION_NONE;
    }
    return false;
}

static int contact_frame_cb(mt_device_ref_t dev, mt_touch_t *touches, int count,
                            double ts, int frame, void *refcon) {
    (void)dev;
    (void)frame;
    (void)refcon;

    pthread_mutex_lock(&g_tp_lock);

    /* Collect currently touching fingers (state 3=making, 4=touching) */
    int cur_ids[MAX_FINGERS];
    float cur_x[MAX_FINGERS], cur_y[MAX_FINGERS];
    int cur_n = 0;
    for (int i = 0; i < count && cur_n < MAX_FINGERS; i++) {
        if (touches[i].state == 3 || touches[i].state == 4) {
            cur_ids[cur_n] = touches[i].identifier;
            cur_x[cur_n] = touches[i].normalized.pos.x;
            cur_y[cur_n] = touches[i].normalized.pos.y;
            cur_n++;
        }
    }

    int prev_n = g_active_count;

    /* Update tracked fingers & detect lifted fingers (for TipTap / corner tap) */
    for (int i = 0; i < MAX_FINGERS; i++) {
        if (!g_fingers[i].active) continue;
        bool still = false;
        for (int j = 0; j < cur_n; j++) {
            if (cur_ids[j] == g_fingers[i].id) {
                g_fingers[i].x = cur_x[j];
                g_fingers[i].y = cur_y[j];
                still = true;
                break;
            }
        }
        if (!still) {
            /* Finger i just lifted */
            double dur = ts - g_fingers[i].start_ts;
            float dx = g_fingers[i].x - g_fingers[i].start_x;
            float dy = g_fingers[i].y - g_fingers[i].start_y;
            float dist = sqrtf(dx * dx + dy * dy);

            /* TipTap: 1+ fingers still resting while this finger tapped briefly */
            if (cur_n >= 1 && dur < 0.25 && dist < 0.06f && !g_swipe_fired) {
                bool fired = false;
                if (cur_n == 1) {
                    float rx = cur_x[0];
                    float delta_x = g_fingers[i].x - rx;
                    if (delta_x < -0.18f) fired = fire_gesture(TP_REST_1_TAP_1_LEFT);
                    else if (delta_x < 0.0f) fired = fire_gesture(TP_REST_1_TAP_1_NEAR_LEFT);
                    else if (delta_x > 0.18f) fired = fire_gesture(TP_REST_1_TAP_1_RIGHT);
                    else fired = fire_gesture(TP_REST_1_TAP_1_NEAR_RIGHT);
                } else if (cur_n == 2) {
                    float minx = cur_x[0] < cur_x[1] ? cur_x[0] : cur_x[1];
                    float maxx = cur_x[0] > cur_x[1] ? cur_x[0] : cur_x[1];
                    if (g_fingers[i].x < minx) fired = fire_gesture(TP_REST_2_TAP_1_LEFT);
                    else if (g_fingers[i].x > maxx) fired = fire_gesture(TP_REST_2_TAP_1_RIGHT);
                    else fired = fire_gesture(TP_REST_2_TAP_1_BETWEEN);
                } else if (cur_n == 3) {
                    float sumx = cur_x[0] + cur_x[1] + cur_x[2];
                    float avgx = sumx / 3.0f;
                    fired = fire_gesture(g_fingers[i].x < avgx ? TP_REST_3_TAP_1_LEFT : TP_REST_3_TAP_1_RIGHT);
                }
                if (fired) g_swipe_fired = true;
            }
            g_fingers[i].active = false;
        }
    }

    /* Add newly arrived fingers */
    for (int j = 0; j < cur_n; j++) {
        bool found = false;
        for (int i = 0; i < MAX_FINGERS; i++) {
            if (g_fingers[i].active && g_fingers[i].id == cur_ids[j]) {
                found = true;
                break;
            }
        }
        if (!found) {
            for (int i = 0; i < MAX_FINGERS; i++) {
                if (!g_fingers[i].active) {
                    g_fingers[i].active = true;
                    g_fingers[i].id = cur_ids[j];
                    g_fingers[i].start_x = cur_x[j];
                    g_fingers[i].start_y = cur_y[j];
                    g_fingers[i].x = cur_x[j];
                    g_fingers[i].y = cur_y[j];
                    g_fingers[i].start_ts = ts;
                    break;
                }
            }
        }
    }

    g_active_count = cur_n;

    if (prev_n == 0 && cur_n > 0) {
        g_session_start = ts;
        g_peak_count = cur_n;
        g_swipe_fired = false;
        g_rest_keep1_from = 0;
        float sx = 0, sy = 0;
        for (int j = 0; j < cur_n; j++) { sx += cur_x[j]; sy += cur_y[j]; }
        g_centroid_start_x = sx / cur_n;
        g_centroid_start_y = sy / cur_n;
    } else if (cur_n > g_peak_count) {
        g_peak_count = cur_n;
        float sx = 0, sy = 0;
        for (int j = 0; j < cur_n; j++) { sx += cur_x[j]; sy += cur_y[j]; }
        g_centroid_start_x = sx / cur_n;
        g_centroid_start_y = sy / cur_n;
    }

    /* Rest 3/4, lift all but 1 (only when actually bound and rested >= 0.20s) */
    if ((g_peak_count == 3 || g_peak_count == 4) && cur_n == 1 &&
        g_rest_keep1_from == 0 && !g_swipe_fired &&
        (ts - g_session_start) >= 0.20 && has_rest_keep1_binding(g_peak_count)) {
        g_rest_keep1_from = g_peak_count;
        g_keep1_start_x = cur_x[0];
        g_keep1_start_y = cur_y[0];
    }

    /* Slide detection for rest_3_keep_1_* and rest_4_keep_1_* */
    if (g_rest_keep1_from > 0 && cur_n == 1 && !g_swipe_fired) {
        float dx = cur_x[0] - g_keep1_start_x;
        float dy = cur_y[0] - g_keep1_start_y;
        const float thr = 0.14f;
        if (fabsf(dx) > thr || fabsf(dy) > thr) {
            bool is3 = (g_rest_keep1_from == 3);
            if (fabsf(dx) >= fabsf(dy)) {
                fire_gesture(dx > 0 ? (is3 ? TP_REST_3_KEEP_1_RIGHT : TP_REST_4_KEEP_1_RIGHT)
                                    : (is3 ? TP_REST_3_KEEP_1_LEFT  : TP_REST_4_KEEP_1_LEFT));
            } else {
                fire_gesture(dy > 0 ? (is3 ? TP_REST_3_KEEP_1_UP   : TP_REST_4_KEEP_1_UP)
                                    : (is3 ? TP_REST_3_KEEP_1_DOWN : TP_REST_4_KEEP_1_DOWN));
            }
            g_swipe_fired = true;
        }
    }

    /* Multi-finger swipes (2-finger left edge, 3-finger, 4-finger) */
    if (!g_swipe_fired && cur_n >= 2) {
        float sx = 0, sy = 0;
        for (int j = 0; j < cur_n; j++) { sx += cur_x[j]; sy += cur_y[j]; }
        float cx = sx / cur_n;
        float cy = sy / cur_n;
        float dx = cx - g_centroid_start_x;
        float dy = cy - g_centroid_start_y;
        const float thr = 0.16f;

        if (cur_n == 2 && g_centroid_start_x < 0.12f && dx > thr) {
            if (fire_gesture(TP_SWIPE_2_LEFT_EDGE)) g_swipe_fired = true;
        } else if (cur_n == 3 && (fabsf(dx) > thr || fabsf(dy) > thr)) {
            bool fired = (fabsf(dx) >= fabsf(dy))
                             ? fire_gesture(dx > 0 ? TP_SWIPE_3_RIGHT : TP_SWIPE_3_LEFT)
                             : fire_gesture(dy > 0 ? TP_SWIPE_3_UP : TP_SWIPE_3_DOWN);
            if (fired) g_swipe_fired = true;
        } else if (cur_n == 4 && (fabsf(dx) > thr || fabsf(dy) > thr)) {
            bool fired = (fabsf(dx) >= fabsf(dy))
                             ? fire_gesture(dx > 0 ? TP_SWIPE_4_RIGHT : TP_SWIPE_4_LEFT)
                             : fire_gesture(dy > 0 ? TP_SWIPE_4_UP : TP_SWIPE_4_DOWN);
            if (fired) g_swipe_fired = true;
        }
    }

    /* All fingers lifted -> finalize taps or rest_N_keep_1 (no slide) */
    if (prev_n > 0 && cur_n == 0) {
        double dur = ts - g_session_start;
        if (!g_swipe_fired) {
            if (g_rest_keep1_from == 3) {
                fire_gesture(TP_REST_3_KEEP_1);
            } else if (g_rest_keep1_from == 4) {
                fire_gesture(TP_REST_4_KEEP_1);
            } else if (dur < 0.35) {
                if (g_peak_count == 1) {
                    if (g_centroid_start_x < 0.22f && g_centroid_start_y > 0.78f) fire_gesture(TP_TAP_1_TOP_LEFT);
                    else if (g_centroid_start_x > 0.78f && g_centroid_start_y > 0.78f) fire_gesture(TP_TAP_1_TOP_RIGHT);
                    else if (g_centroid_start_x < 0.22f && g_centroid_start_y < 0.22f) fire_gesture(TP_TAP_1_BOTTOM_LEFT);
                    else if (g_centroid_start_x > 0.78f && g_centroid_start_y < 0.22f) fire_gesture(TP_TAP_1_BOTTOM_RIGHT);
                } else if (g_peak_count == 3) {
                    fire_gesture(TP_TAP_3);
                } else if (g_peak_count == 4) {
                    fire_gesture(TP_TAP_4);
                }
            }
        }
        g_peak_count = 0;
        g_swipe_fired = false;
        g_rest_keep1_from = 0;
    }

    trackpad_gesture_t pg = g_pending_gesture;
    action_kind_t pa = g_pending_action;
    trackpad_trigger_cb_t cb = g_cb;
    void *ctx = g_cb_ctx;
    g_pending_gesture = TP_NONE;
    g_pending_action = ACTION_NONE;
    pthread_mutex_unlock(&g_tp_lock);

    if (pg != TP_NONE && pa != ACTION_NONE && cb) {
        cb(ctx, pg, pa);
    }
    return 0;
}

bool trackpad_handle_left_click(void) {
    pthread_mutex_lock(&g_tp_lock);
    trackpad_gesture_t matched = TP_NONE;
    if (g_active_count == 3 && g_bindings[TP_CLICK_3] != ACTION_NONE) {
        matched = TP_CLICK_3;
    } else if (g_active_count == 4 && g_bindings[TP_CLICK_4] != ACTION_NONE) {
        matched = TP_CLICK_4;
    } else if (g_active_count == 1) {
        for (int i = 0; i < MAX_FINGERS; i++) {
            if (!g_fingers[i].active) continue;
            float x = g_fingers[i].x, y = g_fingers[i].y;
            if (x < 0.22f && y > 0.78f && g_bindings[TP_CLICK_1_TOP_LEFT] != ACTION_NONE) matched = TP_CLICK_1_TOP_LEFT;
            else if (x > 0.78f && y > 0.78f && g_bindings[TP_CLICK_1_TOP_RIGHT] != ACTION_NONE) matched = TP_CLICK_1_TOP_RIGHT;
            else if (x < 0.22f && y < 0.22f && g_bindings[TP_CLICK_1_BOTTOM_LEFT] != ACTION_NONE) matched = TP_CLICK_1_BOTTOM_LEFT;
            else if (x > 0.78f && y < 0.22f && g_bindings[TP_CLICK_1_BOTTOM_RIGHT] != ACTION_NONE) matched = TP_CLICK_1_BOTTOM_RIGHT;
            break;
        }
    }
    action_kind_t act = (matched != TP_NONE) ? g_bindings[matched] : ACTION_NONE;
    trackpad_trigger_cb_t cb = g_cb;
    void *ctx = g_cb_ctx;
    pthread_mutex_unlock(&g_tp_lock);

    if (matched != TP_NONE && act != ACTION_NONE && cb) {
        cb(ctx, matched, act);
        return true;
    }
    return false;
}

void trackpad_update_bindings(const action_kind_t bindings[TP_COUNT]) {
    pthread_mutex_lock(&g_tp_lock);
    memcpy(g_bindings, bindings, sizeof(g_bindings));
    pthread_mutex_unlock(&g_tp_lock);
}

int trackpad_start(const action_kind_t bindings[TP_COUNT],
                   trackpad_trigger_cb_t cb, void *ctx) {
    trackpad_stop();

    if (!g_mt_handle) {
        g_mt_handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
        if (!g_mt_handle) {
            fprintf(stderr, "warn: [trackpad] could not load MultitouchSupport.framework\n");
            return 0;
        }
    }

    mt_create_list_fn fn_list = (mt_create_list_fn)dlsym(g_mt_handle, "MTDeviceCreateList");
    mt_register_cb_fn fn_reg  = (mt_register_cb_fn)dlsym(g_mt_handle, "MTRegisterContactFrameCallbackWithRefcon");
    mt_start_fn fn_start      = (mt_start_fn)dlsym(g_mt_handle, "MTDeviceStart");
    g_fn_unreg                = (mt_unregister_cb_fn)dlsym(g_mt_handle, "MTUnregisterContactFrameCallback");
    g_fn_stop                 = (mt_stop_fn)dlsym(g_mt_handle, "MTDeviceStop");

    if (!fn_list || !fn_reg || !fn_start) return 0;

    pthread_mutex_lock(&g_tp_lock);
    memcpy(g_bindings, bindings, sizeof(g_bindings));
    g_cb = cb;
    g_cb_ctx = ctx;
    memset(g_fingers, 0, sizeof(g_fingers));
    g_active_count = 0;
    pthread_mutex_unlock(&g_tp_lock);

    CFArrayRef list = fn_list();
    if (!list) return 0;

    CFIndex n = CFArrayGetCount(list);
    for (CFIndex i = 0; i < n && g_mt_dev_count < MAX_MT_DEVS; i++) {
        mt_device_ref_t dev = (mt_device_ref_t)CFArrayGetValueAtIndex(list, i);
        if (!dev) continue;
        CFRetain(dev);
        fn_reg(dev, contact_frame_cb, NULL);
        fn_start(dev, 0);
        g_mt_devs[g_mt_dev_count++] = dev;
    }
    CFRelease(list);
    return g_mt_dev_count;
}

void trackpad_stop(void) {
    for (int i = 0; i < g_mt_dev_count; i++) {
        if (g_fn_unreg) g_fn_unreg(g_mt_devs[i], contact_frame_cb);
        if (g_fn_stop)  g_fn_stop(g_mt_devs[i]);
        CFRelease(g_mt_devs[i]);
        g_mt_devs[i] = NULL;
    }
    g_mt_dev_count = 0;
}
