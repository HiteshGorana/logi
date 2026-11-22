#ifndef OVERLAY_H
#define OVERLAY_H

#include <CoreGraphics/CoreGraphics.h>

/* Show a translucent Apple-blue snap preview rectangle at rect (CG top-left coordinates). */
void overlay_show(CGRect cg_rect);

/* Hide the snap preview rectangle if currently visible. */
void overlay_hide(void);

#endif /* OVERLAY_H */
