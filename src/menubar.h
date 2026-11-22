#ifndef MENUBAR_H
#define MENUBAR_H

#include <stdbool.h>

/* Pure C11 lazy-loaded AppKit NSStatusItem menu bar indicator.
 * Only dlopens AppKit when enabled == true. */
void menubar_set_enabled(bool enabled);
void menubar_update(int battery_pct, bool bsp_enabled, const char *bsp_layout);
void menubar_destroy(void);

#endif /* MENUBAR_H */
