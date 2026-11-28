#include "menubar.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <string.h>

static bool g_enabled = false;
static id g_status_item = NULL;
static id g_menu_target = NULL;
static menubar_action_cb g_cb = NULL;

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

static void on_settings_imp(id self, SEL _cmd, id sender) {
    (void)self; (void)_cmd; (void)sender;
    if (g_cb) g_cb(MENUBAR_ACTION_SETTINGS);
}

static void on_capture_imp(id self, SEL _cmd, id sender) {
    (void)self; (void)_cmd; (void)sender;
    if (g_cb) g_cb(MENUBAR_ACTION_CAPTURE);
}

static void on_quit_imp(id self, SEL _cmd, id sender) {
    (void)self; (void)_cmd; (void)sender;
    if (g_cb) g_cb(MENUBAR_ACTION_QUIT);
}

static id make_menu_target(void) {
    if (g_menu_target) return g_menu_target;
    Class cls = objc_getClass("LogidMenubarTarget");
    if (!cls) {
        Class super = objc_getClass("NSObject");
        if (!super) return NULL;
        cls = objc_allocateClassPair(super, "LogidMenubarTarget", 0);
        if (!cls) return NULL;
        class_addMethod(cls, sel_registerName("onSettings:"), (IMP)on_settings_imp, "v@:@");
        class_addMethod(cls, sel_registerName("onCapture:"), (IMP)on_capture_imp, "v@:@");
        class_addMethod(cls, sel_registerName("onQuit:"), (IMP)on_quit_imp, "v@:@");
        objc_registerClassPair(cls);
    }
    g_menu_target = msg0(msg0((id)cls, "alloc"), "init");
    return g_menu_target;
}

static id make_menu_item(const char *title, const char *action_sel, id target) {
    Class cls = objc_getClass("NSMenuItem");
    if (!cls) return NULL;
    id item = msg0((id)cls, "alloc");
    id ns_title = nsstring_from_utf8(title);
    id ns_key = nsstring_from_utf8("");
    item = ((id (*)(id, SEL, id, SEL, id))objc_msgSend)(
        item, sel_registerName("initWithTitle:action:keyEquivalent:"),
        ns_title, sel_registerName(action_sel), ns_key);
    if (item && target) {
        msg1_id(item, "setTarget:", target);
    }
    return item;
}

static void attach_menu(void) {
    Class cls_menu = objc_getClass("NSMenu");
    Class cls_item = objc_getClass("NSMenuItem");
    if (!cls_menu || !cls_item || !g_status_item) return;

    id target = make_menu_target();
    id menu = msg0(msg0((id)cls_menu, "alloc"), "init");
    if (!menu) return;

    id mi_settings = make_menu_item("Open Settings...", "onSettings:", target);
    id mi_capture  = make_menu_item("Capture Area", "onCapture:", target);
    id mi_sep      = msg0((id)cls_item, "separatorItem");
    id mi_quit     = make_menu_item("Quit Logid Daemon", "onQuit:", target);

    if (mi_settings) { msg1_id(menu, "addItem:", mi_settings); msg0(mi_settings, "release"); }
    if (mi_capture)  { msg1_id(menu, "addItem:", mi_capture);  msg0(mi_capture, "release"); }
    if (mi_sep)      { msg1_id(menu, "addItem:", mi_sep); }
    if (mi_quit)     { msg1_id(menu, "addItem:", mi_quit);     msg0(mi_quit, "release"); }

    msg1_id(g_status_item, "setMenu:", menu);
    msg0(menu, "release");
}

void menubar_set_callback(menubar_action_cb cb) {
    g_cb = cb;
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
        attach_menu();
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
    if (g_menu_target) {
        msg0(g_menu_target, "release");
        g_menu_target = NULL;
    }
}
