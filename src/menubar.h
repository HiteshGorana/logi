#ifndef MENUBAR_H
#define MENUBAR_H

#include <stdbool.h>

typedef enum {
    MENUBAR_ACTION_SETTINGS = 1,
    MENUBAR_ACTION_CAPTURE  = 2,
    MENUBAR_ACTION_QUIT     = 3,
} menubar_action_t;

typedef void (*menubar_action_cb)(menubar_action_t action);

/* Pure C11 lazy-loaded AppKit NSStatusItem menu bar indicator.
 * Only dlopens AppKit when enabled == true. */
void menubar_set_callback(menubar_action_cb cb);
void menubar_set_enabled(bool enabled);
void menubar_update(int battery_pct, bool bsp_enabled, const char *bsp_layout);
void menubar_destroy(void);

#endif /* MENUBAR_H */
