#include "menubar.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <string.h>

static bool g_enabled = false;
static id g_status_item = NULL;

static id msg0(id obj, const char *sel) {
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel_registerName(sel));
}

static void msg1_id(id obj, const char *sel, id v) {
    ((void (*)(id, SEL, id))objc_msgSend)(obj, sel_registerName(sel), v);
}

static id nsstring_from_utf8(const char *s) {
    Class cls = objc_getClass("NSString");
    if (!cls || !s) return NULL;
    return ((id (*)(id, SEL, const char *))objc_msgSend)(
        (id)cls, sel_registerName("stringWithUTF8String:"), s);
}

static void ensure_item(void) {
    if (g_status_item || !g_enabled) return;

    void *ak = dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY);
    if (!ak) return;
    typedef bool (*ns_app_load_fn)(void);
    ns_app_load_fn fn_load = (ns_app_load_fn)dlsym(ak, "NSApplicationLoad");
    if (fn_load) fn_load();

    Class cls_bar = objc_getClass("NSStatusBar");
    if (!cls_bar) return;
    id bar = msg0((id)cls_bar, "systemStatusBar");
    if (!bar) return;

    /* NSVariableStatusItemLength = -1.0 */
    g_status_item = ((id (*)(id, SEL, double))objc_msgSend)(
        bar, sel_registerName("statusItemWithLength:"), -1.0);
    if (g_status_item) {
        msg0(g_status_item, "retain");
    }
}

void menubar_set_enabled(bool enabled) {
    if (g_enabled == enabled) return;
    g_enabled = enabled;
    if (!enabled) {
        menubar_destroy();
    } else {
        ensure_item();
    }
}

void menubar_update(int battery_pct, bool bsp_enabled, const char *bsp_layout) {
    if (!g_enabled) return;
    ensure_item();
    if (!g_status_item) return;

    char title[64];
    const char *tag = NULL;
    if (bsp_enabled && bsp_layout) {
        if (strcmp(bsp_layout, "bsp") == 0) tag = "BSP";
        else if (strcmp(bsp_layout, "stack") == 0) tag = "STK";
        else tag = "FLT";
    }

    if (battery_pct >= 0 && tag) {
        snprintf(title, sizeof(title), "MX %d%% · %s", battery_pct, tag);
    } else if (battery_pct >= 0) {
        snprintf(title, sizeof(title), "MX %d%%", battery_pct);
    } else if (tag) {
        snprintf(title, sizeof(title), "logid · %s", tag);
    } else {
        snprintf(title, sizeof(title), "logid");
    }

    id btn = msg0(g_status_item, "button");
    id ns_title = nsstring_from_utf8(title);
    if (btn && ns_title) {
        msg1_id(btn, "setTitle:", ns_title);
    }
}

void menubar_destroy(void) {
    if (!g_status_item) return;
    Class cls_bar = objc_getClass("NSStatusBar");
    if (cls_bar) {
        id bar = msg0((id)cls_bar, "systemStatusBar");
        if (bar) {
            msg1_id(bar, "removeStatusItem:", g_status_item);
        }
    }
    msg0(g_status_item, "release");
    g_status_item = NULL;
}
