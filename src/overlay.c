#include "overlay.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdbool.h>

static id g_win = NULL;
static bool g_visible = false;
static CGRect g_last_rect = {{0, 0}, {0, 0}};

static id msg0(id obj, const char *sel) {
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel_registerName(sel));
}

static void msg1_bool(id obj, const char *sel, bool v) {
    ((void (*)(id, SEL, bool))objc_msgSend)(obj, sel_registerName(sel), v);
}

static void msg1_id(id obj, const char *sel, id v) {
    ((void (*)(id, SEL, id))objc_msgSend)(obj, sel_registerName(sel), v);
}

static void msg1_long(id obj, const char *sel, long v) {
    ((void (*)(id, SEL, long))objc_msgSend)(obj, sel_registerName(sel), v);
}

static void msg1_double(id obj, const char *sel, double v) {
    ((void (*)(id, SEL, double))objc_msgSend)(obj, sel_registerName(sel), v);
}

static CGRect cg_to_appkit_rect(CGRect r) {
    CGRect main_b = CGDisplayBounds(CGMainDisplayID());
    double y = main_b.size.height - r.origin.y - r.size.height;
    return CGRectMake(r.origin.x, y, r.size.width, r.size.height);
}

static void ensure_window(void) {
    if (g_win) return;
    /* Lazy-load AppKit only on first snap-area drag so daemon startup stays tiny */
    void *ak = dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY);
    if (!ak) return;
    typedef bool (*ns_app_load_fn)(void);
    ns_app_load_fn fn_load = (ns_app_load_fn)dlsym(ak, "NSApplicationLoad");
    if (fn_load) fn_load();

    Class cls_win = objc_getClass("NSWindow");
    Class cls_col = objc_getClass("NSColor");
    if (!cls_win || !cls_col) return;

    id alloc_win = msg0((id)cls_win, "alloc");
    CGRect init_r = CGRectMake(0, 0, 100, 100);
    /* initWithContentRect:styleMask:backing:defer: (styleMask=0 borderless, backing=2 buffered) */
    g_win = ((id (*)(id, SEL, CGRect, unsigned long, unsigned long, bool))objc_msgSend)(
        alloc_win,
        sel_registerName("initWithContentRect:styleMask:backing:defer:"),
        init_r, 0UL, 2UL, false);
    if (!g_win) return;

    msg1_bool(g_win, "setOpaque:", false);
    msg1_bool(g_win, "setHasShadow:", false);
    msg1_bool(g_win, "setIgnoresMouseEvents:", true);
    msg1_long(g_win, "setLevel:", 3L); /* NSFloatingWindowLevel */
    /* NSWindowCollectionBehaviorCanJoinAllSpaces (1) | Stationary (16) */
    msg1_long(g_win, "setCollectionBehavior:", 17L);

    id clear = msg0((id)cls_col, "clearColor");
    msg1_id(g_win, "setBackgroundColor:", clear);

    id view = msg0(g_win, "contentView");
    if (view) {
        msg1_bool(view, "setWantsLayer:", true);
        id layer = msg0(view, "layer");
        if (layer) {
            CGColorRef fill = CGColorCreateSRGB(0.04, 0.52, 1.0, 0.20);
            CGColorRef stroke = CGColorCreateSRGB(0.04, 0.52, 1.0, 0.85);
            ((void (*)(id, SEL, CGColorRef))objc_msgSend)(layer, sel_registerName("setBackgroundColor:"), fill);
            ((void (*)(id, SEL, CGColorRef))objc_msgSend)(layer, sel_registerName("setBorderColor:"), stroke);
            msg1_double(layer, "setBorderWidth:", 2.0);
            msg1_double(layer, "setCornerRadius:", 12.0);
            CGColorRelease(fill);
            CGColorRelease(stroke);
        }
    }
}

void overlay_show(CGRect cg_rect) {
    ensure_window();
    if (!g_win) return;
    if (g_visible && CGRectEqualToRect(g_last_rect, cg_rect)) return;

    g_last_rect = cg_rect;
    CGRect ak = cg_to_appkit_rect(cg_rect);
    ((void (*)(id, SEL, CGRect, bool))objc_msgSend)(
        g_win, sel_registerName("setFrame:display:"), ak, true);
    if (!g_visible) {
        msg1_id(g_win, "orderFrontRegardless", NULL);
        g_visible = true;
    }
}

void overlay_hide(void) {
    if (!g_win || !g_visible) return;
    msg1_id(g_win, "orderOut:", NULL);
    g_visible = false;
}
