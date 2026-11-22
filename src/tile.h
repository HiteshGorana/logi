#ifndef TILE_H
#define TILE_H

#include <ApplicationServices/ApplicationServices.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum {
    TILE_NONE = 0,
    /* Maximize */
    TILE_MAXIMIZE,
    TILE_ALMOST_MAXIMIZE,
    TILE_MAXIMIZE_HEIGHT,
    /* Halves */
    TILE_LEFT,
    TILE_RIGHT,
    TILE_CENTER,
    TILE_TOP,
    TILE_BOTTOM,
    /* Corners */
    TILE_TOP_LEFT,
    TILE_TOP_RIGHT,
    TILE_BOTTOM_LEFT,
    TILE_BOTTOM_RIGHT,
    /* Thirds */
    TILE_FIRST_THIRD,
    TILE_CENTER_THIRD_V,
    TILE_LAST_THIRD,
    TILE_FIRST_TWO_THIRDS,
    TILE_LAST_TWO_THIRDS,
    TILE_TOP_THIRD,
    TILE_CENTER_THIRD,
    TILE_BOTTOM_THIRD,
    TILE_TOP_TWO_THIRDS,
    TILE_BOTTOM_TWO_THIRDS,
    TILE_TOP_LEFT_TWO_THIRDS,
    TILE_TOP_RIGHT_TWO_THIRDS,
    TILE_BOTTOM_LEFT_TWO_THIRDS,
    TILE_BOTTOM_RIGHT_TWO_THIRDS,
    /* Fourths */
    TILE_FIRST_FOURTH,
    TILE_SECOND_FOURTH,
    TILE_THIRD_FOURTH,
    TILE_LAST_FOURTH,
    TILE_FIRST_THREE_FOURTHS,
    TILE_CENTER_THREE_FOURTHS,
    TILE_LAST_THREE_FOURTHS,
    /* Fifths */
    TILE_FIRST_FIFTH,
    TILE_SECOND_FIFTH,
    TILE_THIRD_FIFTH,
    TILE_FOURTH_FIFTH,
    TILE_LAST_FIFTH,
    /* Sixths */
    TILE_TOP_LEFT_SIXTH,
    TILE_TOP_CENTER_SIXTH,
    TILE_TOP_RIGHT_SIXTH,
    TILE_BOTTOM_LEFT_SIXTH,
    TILE_BOTTOM_CENTER_SIXTH,
    TILE_BOTTOM_RIGHT_SIXTH,
    TILE_FIRST_SIXTH,
    TILE_LAST_SIXTH,
    /* Eighths */
    TILE_TOP_LEFT_EIGHTH,
    TILE_TOP_CENTER_LEFT_EIGHTH,
    TILE_TOP_CENTER_RIGHT_EIGHTH,
    TILE_TOP_RIGHT_EIGHTH,
    TILE_BOTTOM_LEFT_EIGHTH,
    TILE_BOTTOM_CENTER_LEFT_EIGHTH,
    TILE_BOTTOM_CENTER_RIGHT_EIGHTH,
    TILE_BOTTOM_RIGHT_EIGHTH,
    /* Ninths */
    TILE_TOP_LEFT_NINTH,
    TILE_TOP_CENTER_NINTH,
    TILE_TOP_RIGHT_NINTH,
    TILE_MIDDLE_LEFT_NINTH,
    TILE_MIDDLE_CENTER_NINTH,
    TILE_MIDDLE_RIGHT_NINTH,
    TILE_BOTTOM_LEFT_NINTH,
    TILE_BOTTOM_CENTER_NINTH,
    TILE_BOTTOM_RIGHT_NINTH,
    /* Fill */
    TILE_FILL_LEFT,
    TILE_FILL_RIGHT,
    TILE_FILL_TOP_LEFT,
    TILE_FILL_TOP_RIGHT,
    TILE_FILL_BOTTOM_LEFT,
    TILE_FILL_BOTTOM_RIGHT,
    /* Display & Space */
    TILE_NEXT_DISPLAY,
    TILE_PREV_DISPLAY,
    TILE_NEXT_DISPLAY_CENTERED,
    TILE_PREV_DISPLAY_CENTERED,
    TILE_NEXT_SPACE,
    TILE_PREV_SPACE,
    /* Snap */
    TILE_SNAP_LEFT,
    TILE_SNAP_RIGHT,
    TILE_SNAP_UP,
    TILE_SNAP_DOWN,
    TILE_SNAP_TOP_LEFT,
    TILE_SNAP_TOP_RIGHT,
    TILE_SNAP_BOTTOM_LEFT,
    TILE_SNAP_BOTTOM_RIGHT,
    /* Size */
    TILE_LARGER,
    TILE_SMALLER,
    TILE_LARGER_WIDTH,
    TILE_SMALLER_WIDTH,
    TILE_LARGER_HEIGHT,
    TILE_SMALLER_HEIGHT,
    /* Other */
    TILE_MOVE_TO_CENTER,
    TILE_UPPER_CENTER,
    TILE_REASONABLE_SIZE,
    TILE_RESTORE,
    TILE_LAST,
    /* Multiple Windows */
    TILE_REVEAL_DESKTOP_EDGE,
    TILE_LEFT_AND_RIGHT,
    TILE_TOP_AND_BOTTOM,
    TILE_LEFT_AND_QUARTERS,
    TILE_RIGHT_AND_QUARTERS,
    TILE_CORNER_TILES,
    TILE_THIRDS_TILES,
    TILE_FOURTHS_TILES,
    TILE_SIXTHS_TILES,
    TILE_CASCADE_ALL,
    TILE_CASCADE_APP,
    TILE_APP_NEXT_DISPLAY,
    TILE_APP_PREV_DISPLAY,
    TILE_COUNT,
} tile_action_t;

typedef struct {
    bool enabled;
    CGKeyCode keycode;
    uint32_t mods; /* bitmask: 1=ctrl, 2=opt, 4=shift, 8=cmd */
} tile_shortcut_t;

typedef struct {
    tile_action_t action;
    const char *name;      /* canonical config key (e.g. "maximize") */
    const char *category;  /* e.g. "Halves", "Corners" */
    const char *default_shortcut; /* e.g. "ctrl+opt+return" or NULL */
} tile_meta_t;

#define TILE_MOD_CTRL  0x01
#define TILE_MOD_OPT   0x02
#define TILE_MOD_SHIFT 0x04
#define TILE_MOD_CMD   0x08

/* Parse/format shortcut strings like "ctrl+opt+left", "ctrl+opt+cmd+right", "none". */
bool tile_parse_shortcut(const char *str, tile_shortcut_t *out);
void tile_format_shortcut(const tile_shortcut_t *sc, char *buf, size_t cap);

/* Lookup action by name or get metadata table. */
tile_action_t tile_parse_action(const char *name);
const tile_meta_t *tile_get_meta(tile_action_t action);

/* Populate shortcuts array (length TILE_COUNT) with Rectangle Pro defaults. */
void tile_init_default_shortcuts(tile_shortcut_t shortcuts[TILE_COUNT]);

/* Execute a tiling action on the frontmost window (or multiple windows). */
bool tile_execute(tile_action_t action, int gap_px);

/* Match a CGEvent keydown against configured shortcuts; returns TILE_NONE if unmatched. */
tile_action_t tile_match_keydown(CGKeyCode keycode, CGEventFlags flags,
                                 const tile_shortcut_t shortcuts[TILE_COUNT]);

/* Drag-to-edge Snap Area state hooks (called from CGEventTap on mouse down/drag/up). */
void tile_snap_on_mouse_down(CGPoint pt);
void tile_snap_on_mouse_drag(CGPoint pt, int gap_px);
tile_action_t tile_snap_on_mouse_up(CGPoint pt, int gap_px);

#endif /* TILE_H */
