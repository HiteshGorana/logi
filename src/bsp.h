#ifndef BSP_H
#define BSP_H

#include "tile.h"
#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#include <stdint.h>

typedef enum {
    BSP_LAYOUT_FLOAT = 0,
    BSP_LAYOUT_BSP   = 1,
    BSP_LAYOUT_STACK = 2,
} bsp_layout_t;

typedef enum {
    BSP_FFM_OFF       = 0,
    BSP_FFM_AUTOFOCUS = 1,
    BSP_FFM_AUTORAISE = 2,
} bsp_ffm_t;

typedef enum {
    BSP_ACT_NONE = 0,
    BSP_ACT_FOCUS_WEST,
    BSP_ACT_FOCUS_EAST,
    BSP_ACT_FOCUS_NORTH,
    BSP_ACT_FOCUS_SOUTH,
    BSP_ACT_SWAP_WEST,
    BSP_ACT_SWAP_EAST,
    BSP_ACT_SWAP_NORTH,
    BSP_ACT_SWAP_SOUTH,
    BSP_ACT_WARP_WEST,
    BSP_ACT_WARP_EAST,
    BSP_ACT_WARP_NORTH,
    BSP_ACT_WARP_SOUTH,
    BSP_ACT_ROTATE,
    BSP_ACT_FLIP_X,
    BSP_ACT_FLIP_Y,
    BSP_ACT_BALANCE,
    BSP_ACT_RESIZE_GROW,
    BSP_ACT_RESIZE_SHRINK,
    BSP_ACT_TOGGLE_FLOAT,
    BSP_ACT_TOGGLE_LAYOUT,
    BSP_ACT_STACK_NEXT,
    BSP_ACT_STACK_PREV,
    BSP_ACT_REFLOW,
    BSP_ACT_COUNT,
} bsp_action_t;

typedef struct {
    bool enabled;
    bsp_layout_t layout;
    bsp_ffm_t focus_follows_mouse;
    int top_padding;
    int bottom_padding;
    int left_padding;
    int right_padding;
    int window_gap;
    double split_ratio;
    char float_apps[256];
    tile_shortcut_t shortcuts[BSP_ACT_COUNT];
} bsp_config_t;

void bsp_config_init(bsp_config_t *cfg);
bsp_layout_t bsp_parse_layout(const char *s);
const char *bsp_layout_name(bsp_layout_t layout);
bsp_ffm_t bsp_parse_ffm(const char *s);
const char *bsp_ffm_name(bsp_ffm_t ffm);
bsp_action_t bsp_parse_action(const char *name);
const char *bsp_action_name(bsp_action_t act);

/* Start/stop automatic BSP/Stack tiling on the main CFRunLoop. */
void bsp_start(const bsp_config_t *cfg, CFRunLoopRef rl);
void bsp_stop(void);
bool bsp_is_active(void);
bool bsp_needs_mouse_move(void);
bsp_layout_t bsp_get_layout(void);

/* Focus-follows-mouse hook (called from CGEventTap on kCGEventMouseMoved). */
void bsp_on_mouse_moved(CGPoint pt);

/* Match a CGEvent keydown against configured [bsp] shortcuts. */
bsp_action_t bsp_match_keydown(CGKeyCode keycode, CGEventFlags flags);

/* Execute a BSP/Stack action on the active daemon state. */
bool bsp_execute(bsp_action_t act);

/* One-shot CLI execution (--bsp <action>). */
bool bsp_oneshot(const bsp_config_t *cfg, bsp_action_t act);

#endif /* BSP_H */
