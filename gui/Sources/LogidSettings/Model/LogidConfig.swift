import Foundation
import SwiftUI

struct LiveDeviceInfo {
    var name: String = "No device detected"
    var transport: String = ""
    var battery: Int? = nil
    var charging: Bool = false
    var dpi: Int? = nil
    var keyboardName: String = "No keyboard detected"
    var keyboardTransport: String = ""
    var keyboardBattery: Int? = nil
    var keyboardCharging: Bool = false
    var daemonRunning: Bool = false
    var daemonInstalled: Bool = false
    var daemonBinaryPath: String? = nil
}

struct LogidConfig: Equatable {
    // [mx_master]
    var dpi: Double = 1600
    var smartshiftMode: String = "ratchet"
    var smartshiftThreshold: Double = 30
    var smartshiftTorque: Double = 50
    var hires: Bool = false
    var invertScroll: Bool = true
    var invertThumbwheel: Bool = false
    var thumbwheelMode: String = "volume"

    // [mx_keys]
    var fnLock: Bool = true
    var backlight: Bool = true
    var backlightLevel: Int = 3
    var osLayout: Int = 1
    var disableKeysMask: Int = 0
    var mxKeysRemap: [String: String] = [:]

    // [gestures]
    var gestureThreshold: Double = 50
    var gestureClick: String = "space_next_loop"
    var gestureUp: String = "mission_control"
    var gestureDown: String = "app_expose"
    var gestureLeft: String = "space_right"
    var gestureRight: String = "space_left"

    // [buttons]
    var btnModeShift: String = "mission_control"
    var btnBack: String = "browser_back"
    var btnForward: String = "browser_forward"
    var btnMiddle: String = "none"

    // [tiling]
    var tilingEnabled: Bool = true
    var tilingSnapAreas: Bool = true
    var tilingGap: Int = 0
    var tileShortcuts: [String: String] = [
        "maximize": "ctrl+opt+return",
        "maximize_height": "ctrl+opt+shift+up",
        "left": "ctrl+opt+left",
        "right": "ctrl+opt+right",
        "top": "ctrl+opt+up",
        "bottom": "ctrl+opt+down",
        "top_left": "ctrl+opt+u",
        "top_right": "ctrl+opt+i",
        "bottom_left": "ctrl+opt+j",
        "bottom_right": "ctrl+opt+k",
        "first_third": "ctrl+opt+d",
        "next_display_centered": "ctrl+opt+cmd+right",
        "prev_display_centered": "ctrl+opt+cmd+left",
        "larger": "ctrl+opt+=",
        "smaller": "ctrl+opt+-",
        "move_to_center": "ctrl+opt+c",
        "restore": "ctrl+opt+delete",
    ]

    // [trackpad]
    var trackpadEnabled: Bool = true
    var trackpadGestures: [String: String] = [
        "click_3": "middle_click",
        "tap_3": "mission_control",
    ]

    // [bsp]
    var bspEnabled: Bool = false
    var bspLayout: String = "bsp"
    var bspFFM: String = "off"
    var bspTopPad: Int = 8
    var bspBottomPad: Int = 8
    var bspLeftPad: Int = 8
    var bspRightPad: Int = 8
    var bspGap: Int = 8
    var bspSplitRatio: Double = 0.50
    var bspFloatApps: String = "System Settings,System Preferences,Calculator,Archive Utility,Activity Monitor"
    var bspShortcuts: [String: String] = [
        "focus_west": "opt+h",
        "focus_south": "opt+j",
        "focus_north": "opt+k",
        "focus_east": "opt+l",
        "swap_west": "opt+shift+h",
        "swap_south": "opt+shift+j",
        "swap_north": "opt+shift+k",
        "swap_east": "opt+shift+l",
        "rotate": "opt+r",
        "balance": "opt+shift+0",
        "resize_grow": "opt+shift+=",
        "resize_shrink": "opt+shift+-",
        "toggle_float": "opt+t",
        "toggle_layout": "opt+m",
        "stack_next": "opt+n",
        "stack_prev": "opt+p",
    ]

    // [daemon]
    var menubarEnabled: Bool = false

    // [radial]
    var radialEnabled: Bool = false
    var radialShortcut: String = "opt+space"
    var radialSlices: [RadialSlice] = RadialSlice.defaults
}

enum ActionCatalog {
    static let all: [(id: String, label: String)] = [
        ("none", "None"),
        ("radial_menu", "Radial Menu"),
        ("launchpad", "Launchpad"),
        ("mission_control", "Mission Control"),
        ("app_expose", "App Exposé"),
        ("space_left", "Space Left"),
        ("space_right", "Space Right"),
        ("space_next_loop", "Cycle Spaces (Loop)"),
        ("browser_back", "Browser Back"),
        ("browser_forward", "Browser Forward"),
        ("copy", "Copy (⌘C)"),
        ("paste", "Paste (⌘V)"),
        ("smartshift_toggle", "Toggle SmartShift"),
        ("volume_up", "Volume Up"),
        ("volume_down", "Volume Down"),
        ("volume_mute", "Mute Audio"),
        ("media_play", "Play / Pause"),
        ("media_next", "Next Track"),
        ("media_prev", "Previous Track"),
        ("middle_click", "Middle Click"),
    ]
}

struct ConfigDiffItem: Identifiable {
    let id: String
    let tab: SettingsTab
    let label: String
    let oldValue: String
    let newValue: String
    let revert: () -> Void
}

