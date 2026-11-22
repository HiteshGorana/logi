#ifndef TRACKPAD_H
#define TRACKPAD_H

#include "inject.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum {
    TP_NONE = 0,
    /* One Touch */
    TP_TAP_1_TOP_LEFT,
    TP_TAP_1_TOP_RIGHT,
    TP_TAP_1_BOTTOM_LEFT,
    TP_TAP_1_BOTTOM_RIGHT,
    TP_CLICK_1_TOP_LEFT,
    TP_CLICK_1_TOP_RIGHT,
    TP_CLICK_1_BOTTOM_LEFT,
    TP_CLICK_1_BOTTOM_RIGHT,
    /* Two Touch */
    TP_SWIPE_2_LEFT_EDGE,
    TP_REST_1_TAP_1_LEFT,
    TP_REST_1_TAP_1_RIGHT,
    TP_REST_1_TAP_1_NEAR_LEFT,
    TP_REST_1_TAP_1_NEAR_RIGHT,
    TP_REST_1_SWIPE_1_DOWN_LEFT,
    TP_REST_1_SWIPE_1_UP_LEFT,
    TP_REST_1_SWIPE_1_DOWN_RIGHT,
    TP_REST_1_SWIPE_1_UP_RIGHT,
    /* Three Touch */
    TP_CLICK_3,
    TP_TAP_3,
    TP_REST_2_TAP_1_BETWEEN,
    TP_REST_2_TAP_1_LEFT,
    TP_REST_2_TAP_1_RIGHT,
    TP_REST_1_SWIPE_2_DOWN_LEFT,
    TP_REST_1_SWIPE_2_UP_LEFT,
    TP_REST_1_SWIPE_2_DOWN_RIGHT,
    TP_REST_1_SWIPE_2_UP_RIGHT,
    TP_SWIPE_3_UP,
    TP_SWIPE_3_DOWN,
    TP_SWIPE_3_LEFT,
    TP_SWIPE_3_RIGHT,
    TP_REST_3_KEEP_1,
    TP_REST_3_KEEP_1_UP,
    TP_REST_3_KEEP_1_DOWN,
    TP_REST_3_KEEP_1_LEFT,
    TP_REST_3_KEEP_1_RIGHT,
    /* Four Touch */
    TP_CLICK_4,
    TP_TAP_4,
    TP_REST_3_TAP_1_LEFT,
    TP_REST_3_TAP_1_RIGHT,
    TP_SWIPE_4_UP,
    TP_SWIPE_4_DOWN,
    TP_SWIPE_4_LEFT,
    TP_SWIPE_4_RIGHT,
    TP_REST_4_KEEP_1,
    TP_REST_4_KEEP_1_UP,
    TP_REST_4_KEEP_1_DOWN,
    TP_REST_4_KEEP_1_LEFT,
    TP_REST_4_KEEP_1_RIGHT,
    TP_COUNT,
} trackpad_gesture_t;

typedef struct {
    trackpad_gesture_t id;
    const char *name;
    const char *category;
    const char *desc;
} trackpad_meta_t;

typedef void (*trackpad_trigger_cb_t)(void *ctx, trackpad_gesture_t gesture, action_kind_t action);

trackpad_gesture_t trackpad_parse_gesture(const char *name);
const trackpad_meta_t *trackpad_get_meta(trackpad_gesture_t g);

/* Start MultitouchSupport.framework listener (returns number of trackpads started). */
int trackpad_start(const action_kind_t bindings[TP_COUNT],
                   trackpad_trigger_cb_t cb, void *ctx);

/* Update bindings live without restarting trackpad devices. */
void trackpad_update_bindings(const action_kind_t bindings[TP_COUNT]);

/* Stop all MultitouchSupport trackpad listeners. */
void trackpad_stop(void);

/* Called from CGEventTap on kCGEventLeftMouseDown.
 * Returns true if a trackpad click gesture matched and fired (caller should swallow click). */
bool trackpad_handle_left_click(void);

#endif /* TRACKPAD_H */
