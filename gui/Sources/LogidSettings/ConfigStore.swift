import Foundation
import SwiftUI

struct LiveDeviceInfo {
    var name: String = "No device detected"
    var transport: String = ""
    var battery: Int? = nil
    var charging: Bool = false
    var dpi: Int? = nil
    var daemonRunning: Bool = false
}

struct LogidConfig {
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
    var osLayout: Int = 0
    var disableKeysMask: Int = 0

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
}

enum ActionCatalog {
    static let all: [(id: String, label: String)] = [
        ("none", "None"),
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

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config = LogidConfig()
    @Published var live = LiveDeviceInfo()
    @Published var statusMessage: String = ""
    @Published var isDirty: Bool = false

    let configURL: URL

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.configURL = home.appendingPathComponent(".config/logid-c/config.ini")
        load()
        refreshLive()
    }

    func load() {
        var cfg = LogidConfig()
        guard let text = try? String(contentsOf: configURL, encoding: .utf8) else {
            self.config = cfg
            self.isDirty = false
            return
        }

        var section = ""
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
                section = String(line[line.index(after: line.startIndex)..<end])
                    .trimmingCharacters(in: .whitespaces).lowercased()
                continue
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces).lowercased()
            var val = String(line[line.index(after: eq)...])
            if let hash = val.firstIndex(where: { $0 == "#" || $0 == ";" }) {
                val = String(val[..<hash])
            }
            val = val.trimmingCharacters(in: .whitespaces)

            func parseBool(_ s: String) -> Bool {
                let l = s.lowercased()
                return l == "1" || l == "true" || l == "yes"
            }

            switch section {
            case "mx_master":
                switch key {
                case "dpi": cfg.dpi = Double(Int(val) ?? 1600)
                case "smartshift_mode": cfg.smartshiftMode = val.lowercased() == "freespin" ? "freespin" : "ratchet"
                case "smartshift_threshold": cfg.smartshiftThreshold = Double(Int(val) ?? 30)
                case "smartshift_torque": cfg.smartshiftTorque = Double(Int(val) ?? 50)
                case "hires": cfg.hires = parseBool(val)
                case "invert_scroll": cfg.invertScroll = parseBool(val)
                case "invert_thumbwheel": cfg.invertThumbwheel = parseBool(val)
                case "thumbwheel_mode": cfg.thumbwheelMode = val.lowercased() == "volume" ? "volume" : "horizontal"
                default: break
                }
            case "mx_keys":
                switch key {
                case "fn_lock": cfg.fnLock = parseBool(val)
                case "backlight": cfg.backlight = parseBool(val)
                case "backlight_level": cfg.backlightLevel = Int(val) ?? 3
                case "os_layout": cfg.osLayout = Int(val) ?? 0
                case "disable_keys_mask": cfg.disableKeysMask = Int(val.replacingOccurrences(of: "0x", with: ""), radix: 16) ?? Int(val) ?? 0
                default: break
                }
            case "gestures":
                switch key {
                case "threshold": cfg.gestureThreshold = Double(Int(val) ?? 50)
                case "click": cfg.gestureClick = val
                case "up": cfg.gestureUp = val
                case "down": cfg.gestureDown = val
                case "left": cfg.gestureLeft = val
                case "right": cfg.gestureRight = val
                default: break
                }
            case "buttons":
                switch key {
                case "mode_shift": cfg.btnModeShift = val
                case "back": cfg.btnBack = val
                case "forward": cfg.btnForward = val
                case "middle": cfg.btnMiddle = val
                default: break
                }
            case "tiling":
                switch key {
                case "enabled": cfg.tilingEnabled = parseBool(val)
                case "snap_areas": cfg.tilingSnapAreas = parseBool(val)
                case "gap": cfg.tilingGap = Int(val) ?? 0
                default: cfg.tileShortcuts[key] = val
                }
            case "trackpad":
                if key == "enabled" { cfg.trackpadEnabled = parseBool(val) }
                else { cfg.trackpadGestures[key] = val }
            case "bsp":
                switch key {
                case "enabled": cfg.bspEnabled = parseBool(val)
                case "layout": cfg.bspLayout = val.lowercased()
                case "focus_follows_mouse": cfg.bspFFM = val.lowercased()
                case "top_padding": cfg.bspTopPad = Int(val) ?? 8
                case "bottom_padding": cfg.bspBottomPad = Int(val) ?? 8
                case "left_padding": cfg.bspLeftPad = Int(val) ?? 8
                case "right_padding": cfg.bspRightPad = Int(val) ?? 8
                case "window_gap": cfg.bspGap = Int(val) ?? 8
                case "split_ratio": cfg.bspSplitRatio = Double(val) ?? 0.50
                case "float_apps": cfg.bspFloatApps = val
                default: cfg.bspShortcuts[key] = val
                }
            case "daemon":
                if key == "menubar" { cfg.menubarEnabled = parseBool(val) }
            default:
                break
            }
        }
        self.config = cfg
        self.isDirty = false
    }

    func saveAndReload() {
        let dir = configURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let c = config
        var out = "# logid-c configuration\n\n"
        out += "[mx_master]\n"
        out += "dpi = \(Int(c.dpi))\n"
        out += "smartshift_mode = \(c.smartshiftMode)\n"
        out += "smartshift_threshold = \(Int(c.smartshiftThreshold))\n"
        out += "smartshift_torque = \(Int(c.smartshiftTorque))\n"
        out += "hires = \(c.hires ? "true" : "false")\n"
        out += "invert_scroll = \(c.invertScroll ? "true" : "false")\n"
        out += "invert_thumbwheel = \(c.invertThumbwheel ? "true" : "false")\n"
        out += "thumbwheel_mode = \(c.thumbwheelMode)\n\n"

        out += "[mx_keys]\n"
        out += "fn_lock = \(c.fnLock ? "true" : "false")\n"
        out += "backlight = \(c.backlight ? "true" : "false")\n"
        out += "backlight_level = \(c.backlightLevel)\n"
        out += "os_layout = \(c.osLayout)\n"
        out += String(format: "disable_keys_mask = 0x%02X\n\n", c.disableKeysMask)

        out += "[gestures]\n"
        out += "threshold = \(Int(c.gestureThreshold))\n"
        out += "click = \(c.gestureClick)\n"
        out += "up = \(c.gestureUp)\n"
        out += "down = \(c.gestureDown)\n"
        out += "left = \(c.gestureLeft)\n"
        out += "right = \(c.gestureRight)\n\n"

        out += "[buttons]\n"
        out += "mode_shift = \(c.btnModeShift)\n"
        out += "back = \(c.btnBack)\n"
        out += "forward = \(c.btnForward)\n"
        out += "middle = \(c.btnMiddle)\n\n"

        out += "[tiling]\n"
        out += "enabled = \(c.tilingEnabled ? "true" : "false")\n"
        out += "snap_areas = \(c.tilingSnapAreas ? "true" : "false")\n"
        out += "gap = \(c.tilingGap)\n"
        for (k, v) in c.tileShortcuts.sorted(by: { $0.key < $1.key }) where !v.isEmpty && v != "none" {
            out += "\(k) = \(v)\n"
        }

        out += "\n[trackpad]\n"
        out += "enabled = \(c.trackpadEnabled ? "true" : "false")\n"
        for (k, v) in c.trackpadGestures.sorted(by: { $0.key < $1.key }) where !v.isEmpty && v != "none" {
            out += "\(k) = \(v)\n"
        }

        out += "\n[bsp]\n"
        out += "enabled = \(c.bspEnabled ? "true" : "false")\n"
        out += "layout = \(c.bspLayout)\n"
        out += "focus_follows_mouse = \(c.bspFFM)\n"
        out += "top_padding = \(c.bspTopPad)\n"
        out += "bottom_padding = \(c.bspBottomPad)\n"
        out += "left_padding = \(c.bspLeftPad)\n"
        out += "right_padding = \(c.bspRightPad)\n"
        out += "window_gap = \(c.bspGap)\n"
        out += String(format: "split_ratio = %.2f\n", c.bspSplitRatio)
        out += "float_apps = \(c.bspFloatApps)\n"
        for (k, v) in c.bspShortcuts.sorted(by: { $0.key < $1.key }) where !v.isEmpty && v != "none" {
            out += "\(k) = \(v)\n"
        }

        out += "\n[daemon]\n"
        out += "menubar = \(c.menubarEnabled ? "true" : "false")\n"

        do {
            try out.write(to: configURL, atomically: true, encoding: .utf8)
            isDirty = false
            if signalDaemonReload() {
                statusMessage = "Saved & reloaded daemon"
            } else {
                statusMessage = "Saved to ~/.config/logid-c/config.ini"
            }
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    private func signalDaemonReload() -> Bool {
        guard let pidText = try? String(contentsOfFile: "/tmp/logid-c.pid", encoding: .utf8),
              let pid = Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 1 else {
            return false
        }
        return kill(pid, SIGHUP) == 0
    }

    func refreshLive() {
        var info = LiveDeviceInfo()
        if let pidText = try? String(contentsOfFile: "/tmp/logid-c.pid", encoding: .utf8),
           let pid = Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)),
           pid > 1, kill(pid, 0) == 0 {
            info.daemonRunning = true
        }

        let candidates = [
            "/usr/local/bin/logid",
            "/Applications/Logid.app/Contents/MacOS/logid",
            FileManager.default.currentDirectoryPath + "/../build/logid",
            FileManager.default.currentDirectoryPath + "/build/logid",
        ]
        guard let bin = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            self.live = info
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = ["--list"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        if let text = String(data: data, encoding: .utf8) {
            for line in text.components(separatedBy: .newlines) {
                if line.contains("[idx=") {
                    if let r = line.range(of: "] ") {
                        let rest = String(line[r.upperBound...])
                        if let paren = rest.firstIndex(of: "(") {
                            info.name = String(rest[..<paren]).trimmingCharacters(in: .whitespaces)
                        }
                    }
                    if let batRange = line.range(of: "Battery: ") {
                        let after = line[batRange.upperBound...]
                        let digits = after.prefix(while: { $0.isNumber })
                        info.battery = Int(digits)
                        info.charging = after.contains("charging")
                    }
                    if line.contains("BLE") { info.transport = "BLE" }
                    else if line.contains("Bolt") { info.transport = "Bolt" }
                    else if line.contains("Unifying") { info.transport = "Unifying" }
                    else if line.contains("USB") { info.transport = "USB" }
                } else if line.contains("DPI:") {
                    let digits = line.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
                    info.dpi = Int(digits)
                }
            }
        }
        self.live = info
    }
}
