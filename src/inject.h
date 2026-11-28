#ifndef INJECT_H
#define INJECT_H

#include <stdbool.h>

typedef enum {
    ACTION_NONE = 0,
    ACTION_MISSION_CONTROL,
    ACTION_APP_EXPOSE,
    ACTION_SPACE_LEFT,
    ACTION_SPACE_RIGHT,
    ACTION_SPACE_NEXT_LOOP,
    ACTION_BROWSER_BACK,
    ACTION_BROWSER_FORWARD,
    ACTION_COPY,
    ACTION_PASTE,
    ACTION_SMARTSHIFT_TOGGLE,
    ACTION_VOLUME_UP,
    ACTION_VOLUME_DOWN,
    ACTION_VOLUME_MUTE,
    ACTION_MEDIA_PLAY,
    ACTION_MEDIA_NEXT,
    ACTION_MEDIA_PREV,
    ACTION_MIDDLE_CLICK,
    ACTION_LAUNCHPAD,
    ACTION_RADIAL_MENU,
    ACTION_COUNT,
} action_kind_t;

/* Register callback invoked when ACTION_RADIAL_MENU fires. */
void inject_set_radial_callback(void (*cb)(void));

/* Parse an action name string (e.g. "mission_control", "space_left"). */
action_kind_t action_parse(const char *name);

/* Return canonical config name for an action. */
const char *action_name(action_kind_t action);

/* Execute a macOS action via CoreGraphics CGEventPost.
 * (ACTION_SMARTSHIFT_TOGGLE is handled at the device layer.) */
void inject_action(action_kind_t action);

/* Run a shell command asynchronously via /bin/sh -c (non-blocking, double-forked). */
void inject_shell_command(const char *cmd);

/* Synthesize a custom keyboard shortcut (e.g. "cmd+shift+4", "ctrl+opt+left"). */
void inject_shortcut(const char *spec);

#endif /* INJECT_H */
