#include "inject.h"

#include <ApplicationServices/ApplicationServices.h>
#include <IOKit/hidsystem/IOHIDLib.h>
#include <IOKit/hidsystem/ev_keymap.h>
#include <string.h>

/* macOS virtual keycodes (HIToolbox/Events.h) */
#define VK_C          0x08
#define VK_V          0x09
#define VK_LBRACKET   0x21
#define VK_RBRACKET   0x1E
#define VK_LEFT       0x7B
#define VK_RIGHT      0x7C
#define VK_DOWN       0x7D
#define VK_UP         0x7E

action_kind_t action_parse(const char *name) {
    if (!name || !*name) return ACTION_NONE;
    if (strcasecmp(name, "mission_control") == 0)  return ACTION_MISSION_CONTROL;
    if (strcasecmp(name, "app_expose") == 0)       return ACTION_APP_EXPOSE;
    if (strcasecmp(name, "space_left") == 0)       return ACTION_SPACE_LEFT;
    if (strcasecmp(name, "space_right") == 0)      return ACTION_SPACE_RIGHT;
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
    return ACTION_NONE;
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
    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    if (!src) return;

    CGEventRef down = CGEventCreateKeyboardEvent(src, key, true);
    CGEventRef up   = CGEventCreateKeyboardEvent(src, key, false);
    if (down && up) {
        CGEventSetFlags(down, flags);
        CGEventSetFlags(up, flags);
        CGEventPost(kCGHIDEventTap, down);
        CGEventPost(kCGHIDEventTap, up);
    }
    if (down) CFRelease(down);
    if (up) CFRelease(up);
    CFRelease(src);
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
        case ACTION_SMARTSHIFT_TOGGLE:
        case ACTION_NONE:
        default:
            break;
    }
}
