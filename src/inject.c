#include "inject.h"
#include "tile.h"

#include <ApplicationServices/ApplicationServices.h>
#include <IOKit/hidsystem/IOHIDLib.h>
#include <IOKit/hidsystem/ev_keymap.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

/* macOS virtual keycodes (HIToolbox/Events.h) */
#define VK_C          0x08
#define VK_V          0x09
#define VK_LBRACKET   0x21
#define VK_RBRACKET   0x1E
#define VK_LEFT       0x7B
#define VK_RIGHT      0x7C
#define VK_DOWN       0x7D
#define VK_UP         0x7E

static void (*g_radial_cb)(void) = NULL;

void inject_set_radial_callback(void (*cb)(void)) {
    g_radial_cb = cb;
}

action_kind_t action_parse(const char *name) {
    if (!name || !*name) return ACTION_NONE;
    if (strcasecmp(name, "mission_control") == 0)  return ACTION_MISSION_CONTROL;
    if (strcasecmp(name, "app_expose") == 0)       return ACTION_APP_EXPOSE;
    if (strcasecmp(name, "space_left") == 0)       return ACTION_SPACE_LEFT;
    if (strcasecmp(name, "space_right") == 0)      return ACTION_SPACE_RIGHT;
    if (strcasecmp(name, "space_next_loop") == 0)  return ACTION_SPACE_NEXT_LOOP;
    if (strcasecmp(name, "browser_back") == 0)     return ACTION_BROWSER_BACK;
    if (strcasecmp(name, "browser_forward") == 0)  return ACTION_BROWSER_FORWARD;
    if (strcasecmp(name, "copy") == 0)             return ACTION_COPY;
    if (strcasecmp(name, "paste") == 0)            return ACTION_PASTE;
    if (strcasecmp(name, "smartshift_toggle") == 0) return ACTION_SMARTSHIFT_TOGGLE;
    if (strcasecmp(name, "volume_up") == 0)        return ACTION_VOLUME_UP;
    if (strcasecmp(name, "volume_down") == 0)      return ACTION_VOLUME_DOWN;
    if (strcasecmp(name, "volume_mute") == 0)      return ACTION_VOLUME_MUTE;
    if (strcasecmp(name, "media_play") == 0)       return ACTION_MEDIA_PLAY;
    if (strcasecmp(name, "media_next") == 0)       return ACTION_MEDIA_NEXT;
    if (strcasecmp(name, "media_prev") == 0)       return ACTION_MEDIA_PREV;
    if (strcasecmp(name, "middle_click") == 0)     return ACTION_MIDDLE_CLICK;
    if (strcasecmp(name, "launchpad") == 0)        return ACTION_LAUNCHPAD;
    if (strcasecmp(name, "radial_menu") == 0)      return ACTION_RADIAL_MENU;
    return ACTION_NONE;
}

const char *action_name(action_kind_t action) {
    switch (action) {
        case ACTION_MISSION_CONTROL:   return "mission_control";
        case ACTION_APP_EXPOSE:        return "app_expose";
        case ACTION_SPACE_LEFT:        return "space_left";
        case ACTION_SPACE_RIGHT:       return "space_right";
        case ACTION_SPACE_NEXT_LOOP:   return "space_next_loop";
        case ACTION_BROWSER_BACK:      return "browser_back";
        case ACTION_BROWSER_FORWARD:   return "browser_forward";
        case ACTION_COPY:              return "copy";
        case ACTION_PASTE:             return "paste";
        case ACTION_SMARTSHIFT_TOGGLE: return "smartshift_toggle";
        case ACTION_VOLUME_UP:         return "volume_up";
        case ACTION_VOLUME_DOWN:       return "volume_down";
        case ACTION_VOLUME_MUTE:       return "volume_mute";
        case ACTION_MEDIA_PLAY:        return "media_play";
        case ACTION_MEDIA_NEXT:        return "media_next";
        case ACTION_MEDIA_PREV:        return "media_prev";
        case ACTION_MIDDLE_CLICK:      return "middle_click";
        case ACTION_LAUNCHPAD:         return "launchpad";
        case ACTION_RADIAL_MENU:       return "radial_menu";
        case ACTION_NONE:
        default:                       return "none";
    }
}

static void post_aux_key(uint32_t key_type) {
    static io_connect_t hid_conn = IO_OBJECT_NULL;
    if (hid_conn == IO_OBJECT_NULL) {
        io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault,
                                                       IOServiceMatching(kIOHIDSystemClass));
        if (svc != IO_OBJECT_NULL) {
            IOServiceOpen(svc, mach_task_self(), kIOHIDParamConnectType, &hid_conn);
            IOObjectRelease(svc);
        }
    }
    if (hid_conn == IO_OBJECT_NULL) return;

    IOGPoint loc = {0, 0};
    NXEventData ev;
    memset(&ev, 0, sizeof(ev));
    ev.compound.subType = NX_SUBTYPE_AUX_CONTROL_BUTTONS;
    ev.compound.misc.L[0] = (int32_t)((key_type << 16) | (0x0A << 8)); /* key down */
    IOHIDPostEvent(hid_conn, NX_SYSDEFINED, loc, &ev, kNXEventDataVersion, 0, false);

    ev.compound.misc.L[0] = (int32_t)((key_type << 16) | (0x0B << 8)); /* key up */
    IOHIDPostEvent(hid_conn, NX_SYSDEFINED, loc, &ev, kNXEventDataVersion, 0, false);
}

static void post_key_combo(CGKeyCode key, CGEventFlags flags) {
    if (!AXIsProcessTrusted()) {
        fprintf(stderr, "warn: Accessibility permission not granted; cannot inject keystrokes.\n");
    }

    /* macOS Dock requires Fn + NumericPad flags on arrow keys for Mission Control / Spaces hotkeys */
    if (key == VK_LEFT || key == VK_RIGHT || key == VK_UP || key == VK_DOWN) {
        flags |= kCGEventFlagMaskSecondaryFn | kCGEventFlagMaskNumericPad;
    }

    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateCombinedSessionState);
    if (!src) return;

    CGEventRef down = CGEventCreateKeyboardEvent(src, key, true);
    CGEventRef up   = CGEventCreateKeyboardEvent(src, key, false);
    if (down && up) {
        CGEventSetFlags(down, flags);
        CGEventSetFlags(up, flags);
        CGEventPost(kCGSessionEventTap, down);
        usleep(15000);
        CGEventPost(kCGSessionEventTap, up);
    }
    if (down) CFRelease(down);
    if (up) CFRelease(up);
    CFRelease(src);
}

/* Return the active display's UUID string (caller must CFRelease), or NULL. */
static CFStringRef active_display_uuid(int conn) {
    typedef CFStringRef (*cgs_active_disp_fn)(int);
    cgs_active_disp_fn active_disp =
        (cgs_active_disp_fn)dlsym(RTLD_DEFAULT, "CGSCopyActiveMenuBarDisplayIdentifier");
    if (active_disp) {
        CFStringRef uuid = active_disp(conn);
        if (uuid) return uuid;
    }

    CGEventRef ev = CGEventCreate(NULL);
    if (!ev) return NULL;
    CGPoint pt = CGEventGetLocation(ev);
    CFRelease(ev);

    CGDirectDisplayID did = 0;
    uint32_t found = 0;
    if (CGGetDisplaysWithPoint(pt, 1, &did, &found) == kCGErrorSuccess && found > 0) {
        CFUUIDRef cf_uuid = CGDisplayCreateUUIDFromDisplayID(did);
        if (cf_uuid) {
            CFStringRef str = CFUUIDCreateString(kCFAllocatorDefault, cf_uuid);
            CFRelease(cf_uuid);
            return str;
        }
    }
    return NULL;
}

/* Move to the next macOS Space on the active display; wrap back to first on last Space. */
static void space_next_loop(void) {
    typedef int (*cgs_main_conn_fn)(void);
    typedef CFArrayRef (*cgs_copy_spaces_fn)(int);

    cgs_main_conn_fn main_conn = (cgs_main_conn_fn)dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    cgs_copy_spaces_fn copy_spaces = (cgs_copy_spaces_fn)dlsym(RTLD_DEFAULT, "CGSCopyManagedDisplaySpaces");

    if (!main_conn || !copy_spaces) {
        post_key_combo(VK_RIGHT, kCGEventFlagMaskControl);
        return;
    }

    int conn = main_conn();
    CFArrayRef displays = copy_spaces(conn);
    if (!displays || CFArrayGetCount(displays) == 0) {
        if (displays) CFRelease(displays);
        post_key_combo(VK_RIGHT, kCGEventFlagMaskControl);
        return;
    }

    CFIndex dcount = CFArrayGetCount(displays);
    CFDictionaryRef disp = (CFDictionaryRef)CFArrayGetValueAtIndex(displays, 0);
    CFStringRef target_uuid = active_display_uuid(conn);
    if (target_uuid) {
        for (CFIndex i = 0; i < dcount; i++) {
            CFDictionaryRef cand = (CFDictionaryRef)CFArrayGetValueAtIndex(displays, i);
            CFStringRef did_str = cand ? CFDictionaryGetValue(cand, CFSTR("Display Identifier")) : NULL;
            if (did_str && CFGetTypeID(did_str) == CFStringGetTypeID() &&
                CFEqual(did_str, target_uuid)) {
                disp = cand;
                break;
            }
        }
        CFRelease(target_uuid);
    }
    CFDictionaryRef cur = CFDictionaryGetValue(disp, CFSTR("Current Space"));
    CFArrayRef spaces = CFDictionaryGetValue(disp, CFSTR("Spaces"));

    int64_t cur_id = 0;
    CFNumberRef cur_num = cur ? CFDictionaryGetValue(cur, CFSTR("id64")) : NULL;
    if (cur_num) CFNumberGetValue(cur_num, kCFNumberSInt64Type, &cur_id);

    CFIndex count = spaces ? CFArrayGetCount(spaces) : 0;
    CFIndex cur_idx = -1;
    for (CFIndex i = 0; i < count; i++) {
        CFDictionaryRef sp = (CFDictionaryRef)CFArrayGetValueAtIndex(spaces, i);
        CFNumberRef sp_num = sp ? CFDictionaryGetValue(sp, CFSTR("id64")) : NULL;
        int64_t sp_id = 0;
        if (sp_num) CFNumberGetValue(sp_num, kCFNumberSInt64Type, &sp_id);
        if (sp_id == cur_id) {
            cur_idx = i;
            break;
        }
    }
    CFRelease(displays);

    if (count > 1 && cur_idx == count - 1) {
        /* Wrap around to Desktop 1 */
        for (CFIndex i = 0; i < count - 1; i++) {
            post_key_combo(VK_LEFT, kCGEventFlagMaskControl);
            usleep(60000);
        }
    } else {
        post_key_combo(VK_RIGHT, kCGEventFlagMaskControl);
    }
}

void inject_action(action_kind_t action) {
    switch (action) {
        case ACTION_MISSION_CONTROL:
            post_key_combo(VK_UP, kCGEventFlagMaskControl);
            break;
        case ACTION_APP_EXPOSE:
            post_key_combo(VK_DOWN, kCGEventFlagMaskControl);
            break;
        case ACTION_SPACE_LEFT:
            post_key_combo(VK_LEFT, kCGEventFlagMaskControl);
            break;
        case ACTION_SPACE_RIGHT:
            post_key_combo(VK_RIGHT, kCGEventFlagMaskControl);
            break;
        case ACTION_SPACE_NEXT_LOOP:
            space_next_loop();
            break;
        case ACTION_BROWSER_BACK:
            post_key_combo(VK_LBRACKET, kCGEventFlagMaskCommand);
            break;
        case ACTION_BROWSER_FORWARD:
            post_key_combo(VK_RBRACKET, kCGEventFlagMaskCommand);
            break;
        case ACTION_COPY:
            post_key_combo(VK_C, kCGEventFlagMaskCommand);
            break;
        case ACTION_PASTE:
            post_key_combo(VK_V, kCGEventFlagMaskCommand);
            break;
        case ACTION_VOLUME_UP:
            post_aux_key(NX_KEYTYPE_SOUND_UP);
            break;
        case ACTION_VOLUME_DOWN:
            post_aux_key(NX_KEYTYPE_SOUND_DOWN);
            break;
        case ACTION_VOLUME_MUTE:
            post_aux_key(NX_KEYTYPE_MUTE);
            break;
        case ACTION_MEDIA_PLAY:
            post_aux_key(NX_KEYTYPE_PLAY);
            break;
        case ACTION_MEDIA_NEXT:
            post_aux_key(NX_KEYTYPE_NEXT);
            break;
        case ACTION_MEDIA_PREV:
            post_aux_key(NX_KEYTYPE_PREVIOUS);
            break;
        case ACTION_MIDDLE_CLICK: {
            CGEventRef cur = CGEventCreate(NULL);
            CGPoint pt = cur ? CGEventGetLocation(cur) : CGPointZero;
            if (cur) CFRelease(cur);
            CGEventRef down = CGEventCreateMouseEvent(NULL, kCGEventOtherMouseDown, pt, kCGMouseButtonCenter);
            CGEventRef up   = CGEventCreateMouseEvent(NULL, kCGEventOtherMouseUp,   pt, kCGMouseButtonCenter);
            if (down && up) {
                CGEventPost(kCGHIDEventTap, down);
                usleep(10000);
                CGEventPost(kCGHIDEventTap, up);
            }
            if (down) CFRelease(down);
            if (up) CFRelease(up);
            break;
        }
        case ACTION_LAUNCHPAD:
            inject_shell_command("open -a Launchpad");
            break;
        case ACTION_RADIAL_MENU:
            if (g_radial_cb) g_radial_cb();
            break;
        case ACTION_SMARTSHIFT_TOGGLE:
        case ACTION_NONE:
        default:
            break;
    }
}

void inject_shell_command(const char *cmd) {
    if (!cmd || !*cmd) return;
    pid_t pid = fork();
    if (pid == 0) {
        if (fork() == 0) {
            setsid();
            execl("/bin/sh", "sh", "-c", cmd, (char *)NULL);
            _exit(127);
        }
        _exit(0);
    } else if (pid > 0) {
        waitpid(pid, NULL, 0);
    }
}

void inject_shortcut(const char *spec) {
    if (!spec || !*spec) return;
    tile_shortcut_t sc;
    if (!tile_parse_shortcut(spec, &sc) || !sc.enabled) return;
    CGEventFlags flags = 0;
    if (sc.mods & TILE_MOD_CTRL)  flags |= kCGEventFlagMaskControl;
    if (sc.mods & TILE_MOD_OPT)   flags |= kCGEventFlagMaskAlternate;
    if (sc.mods & TILE_MOD_SHIFT) flags |= kCGEventFlagMaskShift;
    if (sc.mods & TILE_MOD_CMD)   flags |= kCGEventFlagMaskCommand;
    CGEventRef down = CGEventCreateKeyboardEvent(NULL, sc.keycode, true);
    CGEventRef up   = CGEventCreateKeyboardEvent(NULL, sc.keycode, false);
    if (down && up) {
        CGEventSetFlags(down, flags);
        CGEventSetFlags(up, flags);
        CGEventPost(kCGHIDEventTap, down);
        usleep(10000);
        CGEventPost(kCGHIDEventTap, up);
    }
    if (down) CFRelease(down);
    if (up) CFRelease(up);
}
