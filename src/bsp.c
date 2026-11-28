#include "bsp.h"
#include "log.h"

#include <ApplicationServices/ApplicationServices.h>
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

/* Private-but-standard HIServices symbol used by yabai/Amethyst/AeroSpace */
extern AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *out_wid)
    __attribute__((weak_import));

#define BSP_MAX_DISPLAYS 8
#define BSP_MAX_WINDOWS  64
#define BSP_MAX_FLOATS   64

typedef enum {
    BSP_SPLIT_NONE = 0,
    BSP_SPLIT_VERT,   /* left | right */
    BSP_SPLIT_HORIZ,  /* top  / bottom */
} bsp_split_t;

typedef struct bsp_node {
    struct bsp_node *parent;
    struct bsp_node *left;
    struct bsp_node *right;
    CGWindowID wid;
    pid_t pid;
    bsp_split_t split;
    double ratio;
    CGRect frame;
} bsp_node_t;

typedef struct {
    CGDirectDisplayID disp_id;
    bsp_node_t *root;
    size_t stack_idx;
} bsp_display_t;

typedef struct {
    CGWindowID wid;
    pid_t pid;
    CGRect bounds;
    CGDirectDisplayID disp_id;
    char owner[64];
} win_info_t;

typedef struct {
    bsp_action_t act;
    const char *name;
    const char *default_sc;
} bsp_meta_t;

static const bsp_meta_t k_bsp_meta[BSP_ACT_COUNT] = {
    [BSP_ACT_NONE]          = { BSP_ACT_NONE,          "none",          NULL },
    [BSP_ACT_FOCUS_WEST]    = { BSP_ACT_FOCUS_WEST,    "focus_west",    "opt+h" },
    [BSP_ACT_FOCUS_EAST]    = { BSP_ACT_FOCUS_EAST,    "focus_east",    "opt+l" },
    [BSP_ACT_FOCUS_NORTH]   = { BSP_ACT_FOCUS_NORTH,   "focus_north",   "opt+k" },
    [BSP_ACT_FOCUS_SOUTH]   = { BSP_ACT_FOCUS_SOUTH,   "focus_south",   "opt+j" },
    [BSP_ACT_SWAP_WEST]     = { BSP_ACT_SWAP_WEST,     "swap_west",     "opt+shift+h" },
    [BSP_ACT_SWAP_EAST]     = { BSP_ACT_SWAP_EAST,     "swap_east",     "opt+shift+l" },
    [BSP_ACT_SWAP_NORTH]    = { BSP_ACT_SWAP_NORTH,    "swap_north",    "opt+shift+k" },
    [BSP_ACT_SWAP_SOUTH]    = { BSP_ACT_SWAP_SOUTH,    "swap_south",    "opt+shift+j" },
    [BSP_ACT_WARP_WEST]     = { BSP_ACT_WARP_WEST,     "warp_west",     NULL },
    [BSP_ACT_WARP_EAST]     = { BSP_ACT_WARP_EAST,     "warp_east",     NULL },
    [BSP_ACT_WARP_NORTH]    = { BSP_ACT_WARP_NORTH,    "warp_north",    NULL },
    [BSP_ACT_WARP_SOUTH]    = { BSP_ACT_WARP_SOUTH,    "warp_south",    NULL },
    [BSP_ACT_ROTATE]        = { BSP_ACT_ROTATE,        "rotate",        "opt+r" },
    [BSP_ACT_FLIP_X]        = { BSP_ACT_FLIP_X,        "flip_x",        NULL },
    [BSP_ACT_FLIP_Y]        = { BSP_ACT_FLIP_Y,        "flip_y",        NULL },
    [BSP_ACT_BALANCE]       = { BSP_ACT_BALANCE,       "balance",       "opt+shift+0" },
    [BSP_ACT_RESIZE_GROW]   = { BSP_ACT_RESIZE_GROW,   "resize_grow",   "opt+shift+=" },
    [BSP_ACT_RESIZE_SHRINK] = { BSP_ACT_RESIZE_SHRINK, "resize_shrink", "opt+shift+-" },
    [BSP_ACT_TOGGLE_FLOAT]  = { BSP_ACT_TOGGLE_FLOAT,  "toggle_float",  "opt+t" },
    [BSP_ACT_TOGGLE_LAYOUT] = { BSP_ACT_TOGGLE_LAYOUT, "toggle_layout", "opt+m" },
    [BSP_ACT_STACK_NEXT]    = { BSP_ACT_STACK_NEXT,    "stack_next",    "opt+n" },
    [BSP_ACT_STACK_PREV]    = { BSP_ACT_STACK_PREV,    "stack_prev",    "opt+p" },
    [BSP_ACT_REFLOW]        = { BSP_ACT_REFLOW,        "reflow",        NULL },
};

/* Active daemon state (main thread only) */
static bsp_config_t g_cfg;
static bool g_running = false;
static CFRunLoopTimerRef g_timer = NULL;
static bsp_display_t g_displays[BSP_MAX_DISPLAYS];
static size_t g_disp_count = 0;
static CGWindowID g_floated[BSP_MAX_FLOATS];
static size_t g_floated_count = 0;
static uint64_t g_last_fingerprint = 0;
static CGWindowID g_last_ffm_wid = 0;
static CFAbsoluteTime g_last_ffm_ts = 0.0;

void bsp_config_init(bsp_config_t *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    cfg->enabled = false;
    cfg->layout = BSP_LAYOUT_BSP;
    cfg->top_padding = 8;
    cfg->bottom_padding = 8;
    cfg->left_padding = 8;
    cfg->right_padding = 8;
    cfg->window_gap = 8;
    cfg->split_ratio = 0.50;
    snprintf(cfg->float_apps, sizeof(cfg->float_apps),
             "System Settings,System Preferences,Calculator,Archive Utility,Activity Monitor");
    for (int i = 1; i < BSP_ACT_COUNT; i++) {
        if (k_bsp_meta[i].default_sc) {
            tile_parse_shortcut(k_bsp_meta[i].default_sc, &cfg->shortcuts[i]);
        }
    }
}

bsp_layout_t bsp_parse_layout(const char *s) {
    if (!s) return BSP_LAYOUT_FLOAT;
    if (strcasecmp(s, "bsp") == 0) return BSP_LAYOUT_BSP;
    if (strcasecmp(s, "stack") == 0) return BSP_LAYOUT_STACK;
    return BSP_LAYOUT_FLOAT;
}

const char *bsp_layout_name(bsp_layout_t layout) {
    switch (layout) {
        case BSP_LAYOUT_BSP:   return "bsp";
        case BSP_LAYOUT_STACK: return "stack";
        default:               return "float";
    }
}

bsp_ffm_t bsp_parse_ffm(const char *s) {
    if (!s) return BSP_FFM_OFF;
    if (strcasecmp(s, "autofocus") == 0) return BSP_FFM_AUTOFOCUS;
    if (strcasecmp(s, "autoraise") == 0) return BSP_FFM_AUTORAISE;
    return BSP_FFM_OFF;
}

const char *bsp_ffm_name(bsp_ffm_t ffm) {
    switch (ffm) {
        case BSP_FFM_AUTOFOCUS: return "autofocus";
        case BSP_FFM_AUTORAISE: return "autoraise";
        default:                return "off";
    }
}

bsp_action_t bsp_parse_action(const char *name) {
    if (!name) return BSP_ACT_NONE;
    for (int i = 1; i < BSP_ACT_COUNT; i++) {
        if (k_bsp_meta[i].name && strcasecmp(name, k_bsp_meta[i].name) == 0) {
            return (bsp_action_t)i;
        }
    }
    return BSP_ACT_NONE;
}

const char *bsp_action_name(bsp_action_t act) {
    if (act <= BSP_ACT_NONE || act >= BSP_ACT_COUNT) return "none";
    return k_bsp_meta[act].name;
}

/* ── Tree Helpers ───────────────────────────────────────────────────────── */
static void node_free(bsp_node_t *n) {
    if (!n) return;
    node_free(n->left);
    node_free(n->right);
    free(n);
}

static bool node_is_leaf(const bsp_node_t *n) {
    return n && !n->left && !n->right;
}

static bsp_node_t *node_find_wid(bsp_node_t *n, CGWindowID wid) {
    if (!n) return NULL;
    if (node_is_leaf(n)) return (n->wid == wid) ? n : NULL;
    bsp_node_t *r = node_find_wid(n->left, wid);
    return r ? r : node_find_wid(n->right, wid);
}

static void node_collect_leaves(bsp_node_t *n, bsp_node_t **out, size_t *count, size_t cap) {
    if (!n || *count >= cap) return;
    if (node_is_leaf(n)) {
        out[(*count)++] = n;
        return;
    }
    node_collect_leaves(n->left, out, count, cap);
    node_collect_leaves(n->right, out, count, cap);
}

static bsp_node_t *node_largest_leaf(bsp_node_t *n) {
    bsp_node_t *leaves[BSP_MAX_WINDOWS];
    size_t cnt = 0;
    node_collect_leaves(n, leaves, &cnt, BSP_MAX_WINDOWS);
    bsp_node_t *best = NULL;
    double best_area = -1.0;
    for (size_t i = 0; i < cnt; i++) {
        double a = leaves[i]->frame.size.width * leaves[i]->frame.size.height;
        if (a > best_area) {
            best_area = a;
            best = leaves[i];
        }
    }
    return best;
}

static void tree_insert(bsp_node_t **root, CGWindowID wid, pid_t pid,
                        CGWindowID focus_wid, double ratio) {
    bsp_node_t *leaf = calloc(1, sizeof(*leaf));
    if (!leaf) return;
    leaf->wid = wid;
    leaf->pid = pid;
    leaf->ratio = ratio;

    if (!*root) {
        *root = leaf;
        return;
    }

    bsp_node_t *target = focus_wid ? node_find_wid(*root, focus_wid) : NULL;
    if (!target) target = node_largest_leaf(*root);
    if (!target) target = *root;

    bsp_node_t *split_node = calloc(1, sizeof(*split_node));
    if (!split_node) {
        free(leaf);
        return;
    }
    split_node->split = (target->frame.size.width >= target->frame.size.height)
                            ? BSP_SPLIT_VERT : BSP_SPLIT_HORIZ;
    split_node->ratio = ratio;
    split_node->parent = target->parent;

    if (!target->parent) {
        *root = split_node;
    } else if (target->parent->left == target) {
        target->parent->left = split_node;
    } else {
        target->parent->right = split_node;
    }

    split_node->left = target;
    split_node->right = leaf;
    target->parent = split_node;
    leaf->parent = split_node;
}

static void tree_remove(bsp_node_t **root, bsp_node_t *leaf) {
    if (!root || !*root || !leaf) return;
    bsp_node_t *parent = leaf->parent;
    if (!parent) {
        *root = NULL;
        free(leaf);
        return;
    }
    bsp_node_t *sib = (parent->left == leaf) ? parent->right : parent->left;
    bsp_node_t *grand = parent->parent;
    if (sib) sib->parent = grand;
    if (!grand) {
        *root = sib;
    } else if (grand->left == parent) {
        grand->left = sib;
    } else {
        grand->right = sib;
    }
    free(leaf);
    free(parent);
}

static void tree_compute_frames(bsp_node_t *n, CGRect area, double gap) {
    if (!n) return;
    n->frame = area;
    if (node_is_leaf(n)) return;

    double r = n->ratio;
    if (r < 0.1) r = 0.1;
    if (r > 0.9) r = 0.9;

    CGRect a = area, b = area;
    if (n->split == BSP_SPLIT_VERT) {
        double avail = area.size.width - gap;
        if (avail < 100.0) avail = area.size.width;
        double lw = floor(avail * r);
        a.size.width = lw;
        b.origin.x = area.origin.x + lw + gap;
        b.size.width = (area.origin.x + area.size.width) - b.origin.x;
    } else {
        double avail = area.size.height - gap;
        if (avail < 100.0) avail = area.size.height;
        double th = floor(avail * r);
        a.size.height = th;
        b.origin.y = area.origin.y + th + gap;
        b.size.height = (area.origin.y + area.size.height) - b.origin.y;
    }
    tree_compute_frames(n->left, a, gap);
    tree_compute_frames(n->right, b, gap);
}

static void tree_rotate(bsp_node_t *n) {
    if (!n || node_is_leaf(n)) return;
    if (n->split == BSP_SPLIT_VERT) {
        n->split = BSP_SPLIT_HORIZ;
    } else {
        n->split = BSP_SPLIT_VERT;
        bsp_node_t *tmp = n->left;
        n->left = n->right;
        n->right = tmp;
        n->ratio = 1.0 - n->ratio;
    }
    tree_rotate(n->left);
    tree_rotate(n->right);
}

static void tree_flip(bsp_node_t *n, bsp_split_t axis) {
    if (!n || node_is_leaf(n)) return;
    if (n->split == axis) {
        bsp_node_t *tmp = n->left;
        n->left = n->right;
        n->right = tmp;
        n->ratio = 1.0 - n->ratio;
    }
    tree_flip(n->left, axis);
    tree_flip(n->right, axis);
}

static void tree_balance(bsp_node_t *n) {
    if (!n || node_is_leaf(n)) return;
    n->ratio = 0.5;
    tree_balance(n->left);
    tree_balance(n->right);
}

/* ── macOS Display & Accessibility Helpers ──────────────────────────────── */
static CGRect display_usable_area(CGDirectDisplayID disp) {
    CGRect b = CGDisplayBounds(disp);
    double menu_h = (disp == CGMainDisplayID()) ? 25.0 : 0.0;
    b.origin.y += menu_h;
    b.size.height -= menu_h;

    b.origin.x    += g_cfg.left_padding;
    b.origin.y    += g_cfg.top_padding;
    b.size.width  -= (g_cfg.left_padding + g_cfg.right_padding);
    b.size.height -= (g_cfg.top_padding + g_cfg.bottom_padding);
    if (b.size.width < 200.0) b.size.width = 200.0;
    if (b.size.height < 150.0) b.size.height = 150.0;
    return b;
}

static CGDirectDisplayID display_for_rect(CGRect r, const CGDirectDisplayID *disps, uint32_t dcnt) {
    CGPoint c = { r.origin.x + r.size.width * 0.5, r.origin.y + r.size.height * 0.5 };
    for (uint32_t i = 0; i < dcnt; i++) {
        if (CGRectContainsPoint(CGDisplayBounds(disps[i]), c)) return disps[i];
    }
    return dcnt > 0 ? disps[0] : CGMainDisplayID();
}

static bool is_app_floated(const char *owner) {
    if (!owner || !*owner || !g_cfg.float_apps[0]) return false;
    const char *p = g_cfg.float_apps;
    size_t olen = strlen(owner);
    while (*p) {
        while (*p == ' ' || *p == ',') p++;
        if (!*p) break;
        const char *end = strchr(p, ',');
        size_t len = end ? (size_t)(end - p) : strlen(p);
        while (len > 0 && p[len - 1] == ' ') len--;
        if (len == olen && strncasecmp(p, owner, len) == 0) return true;
        p = end ? end + 1 : p + len;
    }
    return false;
}

static bool is_wid_floated(CGWindowID wid) {
    for (size_t i = 0; i < g_floated_count; i++) {
        if (g_floated[i] == wid) return true;
    }
    return false;
}

static void toggle_wid_floated(CGWindowID wid) {
    for (size_t i = 0; i < g_floated_count; i++) {
        if (g_floated[i] == wid) {
            g_floated[i] = g_floated[--g_floated_count];
            return;
        }
    }
    if (g_floated_count < BSP_MAX_FLOATS) {
        g_floated[g_floated_count++] = wid;
    }
}

static AXUIElementRef ax_find_window(pid_t pid, CGWindowID wid, AXUIElementRef *out_app) {
    if (!_AXUIElementGetWindow) return NULL;
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    if (!app) return NULL;

    CFTypeRef arr_ref = NULL;
    AXUIElementRef found = NULL;
    if (AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &arr_ref) == kAXErrorSuccess &&
        arr_ref && CFGetTypeID(arr_ref) == CFArrayGetTypeID()) {
        CFArrayRef arr = (CFArrayRef)arr_ref;
        CFIndex n = CFArrayGetCount(arr);
        for (CFIndex i = 0; i < n; i++) {
            AXUIElementRef w = (AXUIElementRef)CFArrayGetValueAtIndex(arr, i);
            CGWindowID w_id = 0;
            if (_AXUIElementGetWindow(w, &w_id) == kAXErrorSuccess && w_id == wid) {
                CFRetain(w);
                found = w;
                break;
            }
        }
    }
    if (arr_ref) CFRelease(arr_ref);
    if (found && out_app) {
        *out_app = app;
    } else {
        CFRelease(app);
    }
    return found;
}

static bool ax_is_standard_resizable(AXUIElementRef win) {
    CFTypeRef subrole = NULL;
    bool ok = false;
    if (AXUIElementCopyAttributeValue(win, kAXSubroleAttribute, &subrole) == kAXErrorSuccess && subrole) {
        if (CFGetTypeID(subrole) == CFStringGetTypeID() &&
            CFStringCompare((CFStringRef)subrole, kAXStandardWindowSubrole, 0) == kCFCompareEqualTo) {
            ok = true;
        }
        CFRelease(subrole);
    }
    if (!ok) return false;

    CFTypeRef min_ref = NULL;
    if (AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute, &min_ref) == kAXErrorSuccess && min_ref) {
        if (CFGetTypeID(min_ref) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)min_ref)) {
            ok = false;
        }
        CFRelease(min_ref);
    }
    return ok;
}

static void ax_set_window_frame(AXUIElementRef app, AXUIElementRef win, CGRect f) {
    if (f.size.width < 120.0) f.size.width = 120.0;
    if (f.size.height < 100.0) f.size.height = 100.0;

    /* Chromium/Electron AXEnhancedUserInterface workaround */
    bool restored_eui = false;
    CFTypeRef eui = NULL;
    if (app && AXUIElementCopyAttributeValue(app, CFSTR("AXEnhancedUserInterface"), &eui) == kAXErrorSuccess && eui) {
        if (CFGetTypeID(eui) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)eui)) {
            AXUIElementSetAttributeValue(app, CFSTR("AXEnhancedUserInterface"), kCFBooleanFalse);
            restored_eui = true;
        }
        CFRelease(eui);
    }

    AXValueRef pos = AXValueCreate(kAXValueTypeCGPoint, &f.origin);
    AXValueRef sz  = AXValueCreate(kAXValueTypeCGSize, &f.size);
    if (sz)  { AXUIElementSetAttributeValue(win, kAXSizeAttribute, sz); }
    if (pos) { AXUIElementSetAttributeValue(win, kAXPositionAttribute, pos); }
    if (sz)  { AXUIElementSetAttributeValue(win, kAXSizeAttribute, sz); }
    if (pos) CFRelease(pos);
    if (sz)  CFRelease(sz);

    if (restored_eui && app) {
        AXUIElementSetAttributeValue(app, CFSTR("AXEnhancedUserInterface"), kCFBooleanTrue);
    }
}

static void ax_focus_window(pid_t pid, CGWindowID wid) {
    AXUIElementRef app = NULL;
    AXUIElementRef win = ax_find_window(pid, wid, &app);
    if (!win) return;
    AXUIElementSetAttributeValue(app, kAXFrontmostAttribute, kCFBooleanTrue);
    AXUIElementSetAttributeValue(win, kAXMainAttribute, kCFBooleanTrue);
    AXUIElementPerformAction(win, kAXRaiseAction);
    CFRelease(win);
    CFRelease(app);
}

static size_t enumerate_onscreen_windows(win_info_t *out, size_t cap,
                                         CGWindowID *out_front_wid,
                                         uint64_t *out_fingerprint) {
    CGDirectDisplayID disps[BSP_MAX_DISPLAYS];
    uint32_t dcnt = 0;
    CGGetActiveDisplayList(BSP_MAX_DISPLAYS, disps, &dcnt);

    CFArrayRef list = CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
        kCGNullWindowID);
    if (!list) return 0;

    size_t count = 0;
    CGWindowID front_wid = 0;
    uint64_t fp = 1469598103934665603ULL;
    fp ^= dcnt;
    fp *= 1099511628211ULL;

    CFIndex n = CFArrayGetCount(list);
    for (CFIndex i = 0; i < n && count < cap; i++) {
        CFDictionaryRef d = (CFDictionaryRef)CFArrayGetValueAtIndex(list, i);
        CFNumberRef layer_ref = CFDictionaryGetValue(d, kCGWindowLayer);
        int layer = 0;
        if (!layer_ref || !CFNumberGetValue(layer_ref, kCFNumberIntType, &layer) || layer != 0)
            continue;

        CFNumberRef wid_ref = CFDictionaryGetValue(d, kCGWindowNumber);
        CFNumberRef pid_ref = CFDictionaryGetValue(d, kCGWindowOwnerPID);
        CFDictionaryRef bdict = CFDictionaryGetValue(d, kCGWindowBounds);
        if (!wid_ref || !pid_ref || !bdict) continue;

        uint32_t wid = 0;
        pid_t pid = 0;
        CGRect bounds = CGRectZero;
        CFNumberGetValue(wid_ref, kCFNumberSInt32Type, &wid);
        CFNumberGetValue(pid_ref, kCFNumberIntType, &pid);
        CGRectMakeWithDictionaryRepresentation(bdict, &bounds);
        if (bounds.size.width < 120.0 || bounds.size.height < 100.0) continue;

        char owner[64] = "";
        CFStringRef oname = CFDictionaryGetValue(d, kCGWindowOwnerName);
        if (oname && CFGetTypeID(oname) == CFStringGetTypeID()) {
            CFStringGetCString(oname, owner, sizeof(owner), kCFStringEncodingUTF8);
        }

        if (front_wid == 0) front_wid = wid;
        if (is_app_floated(owner) || is_wid_floated(wid)) continue;

        /* Skip fullscreen windows (covering full display bounds) */
        CGDirectDisplayID disp = display_for_rect(bounds, disps, dcnt);
        CGRect db = CGDisplayBounds(disp);
        if (fabs(bounds.size.width - db.size.width) < 2.0 &&
            fabs(bounds.size.height - db.size.height) < 2.0) {
            continue;
        }

        out[count].wid = wid;
        out[count].pid = pid;
        out[count].bounds = bounds;
        out[count].disp_id = disp;
        snprintf(out[count].owner, sizeof(out[count].owner), "%s", owner);
        count++;

        fp ^= ((uint64_t)wid << 16) ^ (uint64_t)disp;
        fp *= 1099511628211ULL;
    }
    CFRelease(list);

    if (out_front_wid) *out_front_wid = front_wid;
    if (out_fingerprint) *out_fingerprint = fp;
    return count;
}

static bsp_display_t *get_or_create_display(CGDirectDisplayID disp_id) {
    for (size_t i = 0; i < g_disp_count; i++) {
        if (g_displays[i].disp_id == disp_id) return &g_displays[i];
    }
    if (g_disp_count < BSP_MAX_DISPLAYS) {
        bsp_display_t *d = &g_displays[g_disp_count++];
        memset(d, 0, sizeof(*d));
        d->disp_id = disp_id;
        return d;
    }
    return &g_displays[0];
}

/* ── Reconcile & Apply Layout ───────────────────────────────────────────── */
static void bsp_apply_all(void) {
    if (g_cfg.layout == BSP_LAYOUT_FLOAT) return;

    for (size_t i = 0; i < g_disp_count; i++) {
        bsp_display_t *d = &g_displays[i];
        if (!d->root) continue;
        CGRect area = display_usable_area(d->disp_id);

        if (g_cfg.layout == BSP_LAYOUT_BSP) {
            tree_compute_frames(d->root, area, (double)g_cfg.window_gap);
        }

        bsp_node_t *leaves[BSP_MAX_WINDOWS];
        size_t cnt = 0;
        node_collect_leaves(d->root, leaves, &cnt, BSP_MAX_WINDOWS);
        for (size_t j = 0; j < cnt; j++) {
            CGRect target = (g_cfg.layout == BSP_LAYOUT_STACK) ? area : leaves[j]->frame;
            AXUIElementRef app = NULL;
            AXUIElementRef win = ax_find_window(leaves[j]->pid, leaves[j]->wid, &app);
            if (win) {
                ax_set_window_frame(app, win, target);
                CFRelease(win);
                CFRelease(app);
            }
        }
    }
}

static void bsp_reconcile(bool force_apply) {
    if (g_cfg.layout == BSP_LAYOUT_FLOAT) return;

    win_info_t wins[BSP_MAX_WINDOWS];
    CGWindowID front_wid = 0;
    uint64_t fp = 0;
    size_t wcnt = enumerate_onscreen_windows(wins, BSP_MAX_WINDOWS, &front_wid, &fp);

    if (!force_apply && fp == g_last_fingerprint) return;
    g_last_fingerprint = fp;

    /* 1. Remove leaves whose windows are no longer present on that display */
    for (size_t di = 0; di < g_disp_count; di++) {
        bsp_node_t *leaves[BSP_MAX_WINDOWS];
        size_t lcnt = 0;
        node_collect_leaves(g_displays[di].root, leaves, &lcnt, BSP_MAX_WINDOWS);
        for (size_t li = 0; li < lcnt; li++) {
            bool alive = false;
            for (size_t wi = 0; wi < wcnt; wi++) {
                if (wins[wi].wid == leaves[li]->wid &&
                    wins[wi].disp_id == g_displays[di].disp_id) {
                    alive = true;
                    break;
                }
            }
            if (!alive) {
                tree_remove(&g_displays[di].root, leaves[li]);
            }
        }
    }

    /* 2. Insert new standard resizable windows */
    for (size_t wi = 0; wi < wcnt; wi++) {
        bsp_display_t *d = get_or_create_display(wins[wi].disp_id);
        if (node_find_wid(d->root, wins[wi].wid)) continue;

        AXUIElementRef app = NULL;
        AXUIElementRef win = ax_find_window(wins[wi].pid, wins[wi].wid, &app);
        bool ok = win && ax_is_standard_resizable(win);
        if (win) CFRelease(win);
        if (app) CFRelease(app);
        if (!ok) continue;

        if (d->root) {
            tree_compute_frames(d->root, display_usable_area(d->disp_id), (double)g_cfg.window_gap);
        }
        tree_insert(&d->root, wins[wi].wid, wins[wi].pid, front_wid, g_cfg.split_ratio);
    }

    bsp_apply_all();
}

static void bsp_timer_cb(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    (void)info;
    if (g_running && g_cfg.enabled && g_cfg.layout != BSP_LAYOUT_FLOAT) {
        bsp_reconcile(false);
    }
}

/* ── Directional Neighbor Lookup ────────────────────────────────────────── */
static bsp_node_t *find_neighbor(bsp_display_t *d, bsp_node_t *cur, int dx, int dy) {
    bsp_node_t *leaves[BSP_MAX_WINDOWS];
    size_t cnt = 0;
    node_collect_leaves(d->root, leaves, &cnt, BSP_MAX_WINDOWS);

    double cx = cur->frame.origin.x + cur->frame.size.width * 0.5;
    double cy = cur->frame.origin.y + cur->frame.size.height * 0.5;
    bsp_node_t *best = NULL;
    double best_score = 1e18;

    for (size_t i = 0; i < cnt; i++) {
        if (leaves[i] == cur) continue;
        double lx = leaves[i]->frame.origin.x + leaves[i]->frame.size.width * 0.5;
        double ly = leaves[i]->frame.origin.y + leaves[i]->frame.size.height * 0.5;
        double vx = lx - cx;
        double vy = ly - cy;

        if (dx < 0 && vx >= -5.0) continue;
        if (dx > 0 && vx <=  5.0) continue;
        if (dy < 0 && vy >= -5.0) continue;
        if (dy > 0 && vy <=  5.0) continue;

        double primary = (dx != 0) ? fabs(vx) : fabs(vy);
        double secondary = (dx != 0) ? fabs(vy) : fabs(vx);
        double score = primary + secondary * 2.0;
        if (score < best_score) {
            best_score = score;
            best = leaves[i];
        }
    }
    return best;
}

static bool find_focused_leaf(bsp_display_t **out_d, bsp_node_t **out_leaf, CGWindowID *out_wid) {
    win_info_t wins[BSP_MAX_WINDOWS];
    CGWindowID front_wid = 0;
    enumerate_onscreen_windows(wins, BSP_MAX_WINDOWS, &front_wid, NULL);
    if (out_wid) *out_wid = front_wid;
    if (!front_wid) return false;

    for (size_t i = 0; i < g_disp_count; i++) {
        bsp_node_t *leaf = node_find_wid(g_displays[i].root, front_wid);
        if (leaf) {
            *out_d = &g_displays[i];
            *out_leaf = leaf;
            return true;
        }
    }
    return false;
}

/* ── Public Lifecycle & Execution ───────────────────────────────────────── */
void bsp_start(const bsp_config_t *cfg, CFRunLoopRef rl) {
    bsp_stop();
    if (!cfg || !cfg->enabled) return;

    g_cfg = *cfg;
    if (g_cfg.split_ratio < 0.1) g_cfg.split_ratio = 0.1;
    if (g_cfg.split_ratio > 0.9) g_cfg.split_ratio = 0.9;
    g_running = true;
    g_last_fingerprint = 0;

    if (rl) {
        g_timer = CFRunLoopTimerCreate(kCFAllocatorDefault,
                                       CFAbsoluteTimeGetCurrent() + 0.25,
                                       0.35, 0, 0, bsp_timer_cb, NULL);
        if (g_timer) {
            CFRunLoopTimerSetTolerance(g_timer, 0.08);
            CFRunLoopAddTimer(rl, g_timer, kCFRunLoopCommonModes);
        }
    }
    log_info("bsp", "Automatic tiling enabled | layout=%s gap=%d pad=%d/%d/%d/%d ratio=%.2f",
             bsp_layout_name(g_cfg.layout), g_cfg.window_gap,
             g_cfg.top_padding, g_cfg.bottom_padding,
             g_cfg.left_padding, g_cfg.right_padding, g_cfg.split_ratio);
}

void bsp_stop(void) {
    if (g_timer) {
        CFRunLoopTimerInvalidate(g_timer);
        CFRelease(g_timer);
        g_timer = NULL;
    }
    for (size_t i = 0; i < g_disp_count; i++) {
        node_free(g_displays[i].root);
        g_displays[i].root = NULL;
    }
    g_disp_count = 0;
    g_floated_count = 0;
    g_last_fingerprint = 0;
    g_running = false;
}

bool bsp_is_active(void) {
    return g_running && g_cfg.enabled;
}

bool bsp_needs_mouse_move(void) {
    return g_running && g_cfg.enabled && g_cfg.focus_follows_mouse != BSP_FFM_OFF;
}

bsp_layout_t bsp_get_layout(void) {
    return g_cfg.layout;
}

void bsp_on_mouse_moved(CGPoint pt) {
    if (!g_running || !g_cfg.enabled ||
        g_cfg.focus_follows_mouse == BSP_FFM_OFF ||
        g_cfg.layout == BSP_LAYOUT_FLOAT) {
        return;
    }
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - g_last_ffm_ts < 0.08) return;
    g_last_ffm_ts = now;

    for (size_t di = 0; di < g_disp_count; di++) {
        bsp_node_t *leaves[BSP_MAX_WINDOWS];
        size_t cnt = 0;
        node_collect_leaves(g_displays[di].root, leaves, &cnt, BSP_MAX_WINDOWS);
        for (size_t i = 0; i < cnt; i++) {
            if (CGRectContainsPoint(leaves[i]->frame, pt)) {
                if (leaves[i]->wid != g_last_ffm_wid) {
                    g_last_ffm_wid = leaves[i]->wid;
                    AXUIElementRef app = NULL;
                    AXUIElementRef win = ax_find_window(leaves[i]->pid, leaves[i]->wid, &app);
                    if (win) {
                        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute, kCFBooleanTrue);
                        AXUIElementSetAttributeValue(win, kAXMainAttribute, kCFBooleanTrue);
                        if (g_cfg.focus_follows_mouse == BSP_FFM_AUTORAISE) {
                            AXUIElementPerformAction(win, kAXRaiseAction);
                        }
                        CFRelease(win);
                        CFRelease(app);
                    }
                }
                return;
            }
        }
    }
}

bsp_action_t bsp_match_keydown(CGKeyCode keycode, CGEventFlags flags) {
    if (!g_running || !g_cfg.enabled) return BSP_ACT_NONE;
    uint32_t mods = 0;
    if (flags & kCGEventFlagMaskControl)   mods |= TILE_MOD_CTRL;
    if (flags & kCGEventFlagMaskAlternate) mods |= TILE_MOD_OPT;
    if (flags & kCGEventFlagMaskShift)     mods |= TILE_MOD_SHIFT;
    if (flags & kCGEventFlagMaskCommand)   mods |= TILE_MOD_CMD;
    if (mods == 0) return BSP_ACT_NONE;

    for (int i = 1; i < BSP_ACT_COUNT; i++) {
        if (g_cfg.shortcuts[i].enabled &&
            g_cfg.shortcuts[i].keycode == keycode &&
            g_cfg.shortcuts[i].mods == mods) {
            return (bsp_action_t)i;
        }
    }
    return BSP_ACT_NONE;
}

bool bsp_execute(bsp_action_t act) {
    if (act <= BSP_ACT_NONE || act >= BSP_ACT_COUNT) return false;

    if (act == BSP_ACT_TOGGLE_LAYOUT) {
        g_cfg.layout = (bsp_layout_t)((g_cfg.layout + 1) % 3);
        log_info("bsp", "Layout -> %s", bsp_layout_name(g_cfg.layout));
        g_last_fingerprint = 0;
        if (g_cfg.layout != BSP_LAYOUT_FLOAT) bsp_reconcile(true);
        return true;
    }

    if (act == BSP_ACT_REFLOW) {
        g_last_fingerprint = 0;
        bsp_reconcile(true);
        return true;
    }

    if (act == BSP_ACT_TOGGLE_FLOAT) {
        bsp_display_t *d = NULL;
        bsp_node_t *leaf = NULL;
        CGWindowID wid = 0;
        find_focused_leaf(&d, &leaf, &wid);
        if (!wid) return false;
        toggle_wid_floated(wid);
        log_info("bsp", "Window %u float=%s", wid, is_wid_floated(wid) ? "on" : "off");
        g_last_fingerprint = 0;
        bsp_reconcile(true);
        return true;
    }

    if (g_cfg.layout == BSP_LAYOUT_FLOAT) return false;
    bsp_reconcile(false);

    bsp_display_t *d = NULL;
    bsp_node_t *cur = NULL;
    if (!find_focused_leaf(&d, &cur, NULL) || !d || !cur) return false;

    if (act == BSP_ACT_STACK_NEXT || act == BSP_ACT_STACK_PREV) {
        bsp_node_t *leaves[BSP_MAX_WINDOWS];
        size_t cnt = 0;
        node_collect_leaves(d->root, leaves, &cnt, BSP_MAX_WINDOWS);
        if (cnt < 2) return false;
        size_t idx = 0;
        for (size_t i = 0; i < cnt; i++) {
            if (leaves[i] == cur) { idx = i; break; }
        }
        size_t next = (act == BSP_ACT_STACK_NEXT) ? ((idx + 1) % cnt) : ((idx + cnt - 1) % cnt);
        ax_focus_window(leaves[next]->pid, leaves[next]->wid);
        return true;
    }

    int dx = 0, dy = 0;
    if (act == BSP_ACT_FOCUS_WEST || act == BSP_ACT_SWAP_WEST || act == BSP_ACT_WARP_WEST) dx = -1;
    if (act == BSP_ACT_FOCUS_EAST || act == BSP_ACT_SWAP_EAST || act == BSP_ACT_WARP_EAST) dx =  1;
    if (act == BSP_ACT_FOCUS_NORTH || act == BSP_ACT_SWAP_NORTH || act == BSP_ACT_WARP_NORTH) dy = -1;
    if (act == BSP_ACT_FOCUS_SOUTH || act == BSP_ACT_SWAP_SOUTH || act == BSP_ACT_WARP_SOUTH) dy =  1;

    if (dx != 0 || dy != 0) {
        bsp_node_t *nb = find_neighbor(d, cur, dx, dy);
        if (!nb) return false;

        if (act >= BSP_ACT_FOCUS_WEST && act <= BSP_ACT_FOCUS_SOUTH) {
            ax_focus_window(nb->pid, nb->wid);
            return true;
        }
        if (act >= BSP_ACT_SWAP_WEST && act <= BSP_ACT_SWAP_SOUTH) {
            CGWindowID tw = cur->wid; pid_t tp = cur->pid;
            cur->wid = nb->wid; cur->pid = nb->pid;
            nb->wid = tw; nb->pid = tp;
            bsp_apply_all();
            return true;
        }
        if (act >= BSP_ACT_WARP_WEST && act <= BSP_ACT_WARP_SOUTH) {
            CGWindowID w = cur->wid; pid_t p = cur->pid;
            CGWindowID target_w = nb->wid;
            tree_remove(&d->root, cur);
            tree_compute_frames(d->root, display_usable_area(d->disp_id), (double)g_cfg.window_gap);
            tree_insert(&d->root, w, p, target_w, g_cfg.split_ratio);
            bsp_apply_all();
            return true;
        }
    }

    switch (act) {
        case BSP_ACT_ROTATE:
            tree_rotate(d->root);
            bsp_apply_all();
            return true;
        case BSP_ACT_FLIP_X:
            tree_flip(d->root, BSP_SPLIT_VERT);
            bsp_apply_all();
            return true;
        case BSP_ACT_FLIP_Y:
            tree_flip(d->root, BSP_SPLIT_HORIZ);
            bsp_apply_all();
            return true;
        case BSP_ACT_BALANCE:
            tree_balance(d->root);
            bsp_apply_all();
            return true;
        case BSP_ACT_RESIZE_GROW:
        case BSP_ACT_RESIZE_SHRINK:
            if (cur->parent) {
                double delta = (act == BSP_ACT_RESIZE_GROW) ? 0.05 : -0.05;
                if (cur->parent->right == cur) delta = -delta;
                cur->parent->ratio += delta;
                if (cur->parent->ratio < 0.15) cur->parent->ratio = 0.15;
                if (cur->parent->ratio > 0.85) cur->parent->ratio = 0.85;
                bsp_apply_all();
                return true;
            }
            return false;
        default:
            return false;
    }
}

bool bsp_oneshot(const bsp_config_t *cfg, bsp_action_t act) {
    bsp_config_t tmp = *cfg;
    tmp.enabled = true;
    if (tmp.layout == BSP_LAYOUT_FLOAT) tmp.layout = BSP_LAYOUT_BSP;
    bsp_start(&tmp, NULL);
    bsp_reconcile(true);
    bool ok = (act == BSP_ACT_REFLOW) ? true : bsp_execute(act);
    bsp_stop();
    return ok;
}
