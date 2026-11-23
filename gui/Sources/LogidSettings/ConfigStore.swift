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
    var osLayout: Int = 0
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
}

enum ActionCatalog {
    static let all: [(id: String, label: String)] = [
        ("none", "None"),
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

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config = LogidConfig()
    @Published var live = LiveDeviceInfo()
    @Published var statusMessage: String = ""
    @Published var isDirty: Bool = false
    @Published private(set) var savedConfig = LogidConfig()

    var hasUnsavedChanges: Bool {
        config != savedConfig
    }

    func hasUnsavedChanges(for tab: SettingsTab) -> Bool {
        switch tab {
        case .mouse:
            return config.dpi != savedConfig.dpi ||
                config.smartshiftMode != savedConfig.smartshiftMode ||
                config.smartshiftThreshold != savedConfig.smartshiftThreshold ||
                config.smartshiftTorque != savedConfig.smartshiftTorque ||
                config.hires != savedConfig.hires ||
                config.invertScroll != savedConfig.invertScroll ||
                config.invertThumbwheel != savedConfig.invertThumbwheel ||
                config.thumbwheelMode != savedConfig.thumbwheelMode
        case .gestures:
            return config.gestureThreshold != savedConfig.gestureThreshold ||
                config.gestureClick != savedConfig.gestureClick ||
                config.gestureUp != savedConfig.gestureUp ||
                config.gestureDown != savedConfig.gestureDown ||
                config.gestureLeft != savedConfig.gestureLeft ||
                config.gestureRight != savedConfig.gestureRight
        case .buttons:
            return config.btnModeShift != savedConfig.btnModeShift ||
                config.btnBack != savedConfig.btnBack ||
                config.btnForward != savedConfig.btnForward ||
                config.btnMiddle != savedConfig.btnMiddle
        case .keyboard:
            return config.fnLock != savedConfig.fnLock ||
                config.backlight != savedConfig.backlight ||
                config.backlightLevel != savedConfig.backlightLevel ||
                config.osLayout != savedConfig.osLayout ||
                config.disableKeysMask != savedConfig.disableKeysMask ||
                config.mxKeysRemap != savedConfig.mxKeysRemap
        case .trackpad:
            return config.trackpadEnabled != savedConfig.trackpadEnabled ||
                config.trackpadGestures != savedConfig.trackpadGestures
        case .tiling:
            return config.tilingEnabled != savedConfig.tilingEnabled ||
                config.tilingSnapAreas != savedConfig.tilingSnapAreas ||
                config.tilingGap != savedConfig.tilingGap ||
                config.tileShortcuts != savedConfig.tileShortcuts
        case .bsp:
            return config.bspEnabled != savedConfig.bspEnabled ||
                config.bspLayout != savedConfig.bspLayout ||
                config.bspFFM != savedConfig.bspFFM ||
                config.bspTopPad != savedConfig.bspTopPad ||
                config.bspBottomPad != savedConfig.bspBottomPad ||
                config.bspLeftPad != savedConfig.bspLeftPad ||
                config.bspRightPad != savedConfig.bspRightPad ||
                config.bspGap != savedConfig.bspGap ||
                config.bspSplitRatio != savedConfig.bspSplitRatio ||
                config.bspFloatApps != savedConfig.bspFloatApps ||
                config.bspShortcuts != savedConfig.bspShortcuts
        case .daemon:
            return config.menubarEnabled != savedConfig.menubarEnabled
        }
    }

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
            self.savedConfig = cfg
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
            case "mx_keys_remap":
                if !val.isEmpty && val.lowercased() != "none" {
                    cfg.mxKeysRemap[key] = val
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
        self.savedConfig = cfg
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

        if !c.mxKeysRemap.isEmpty {
            out += "[mx_keys_remap]\n"
            for (k, v) in c.mxKeysRemap.sorted(by: { $0.key < $1.key }) where !v.isEmpty && v != "none" {
                out += "\(k) = \(v)\n"
            }
            out += "\n"
        }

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
            savedConfig = config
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

    var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.logid-c.agent.plist")
    }

    var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/logid-c.log")
    }

    var errLogURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/logid-c.err")
    }

    func findDaemonBinary() -> String? {
        let exeDir = Bundle.main.executableURL?.deletingLastPathComponent().path ?? ""
        let candidates = [
            "/Applications/Logid.app/Contents/MacOS/logid",
            "/usr/local/bin/logid",
            FileManager.default.currentDirectoryPath + "/build/logid",
            FileManager.default.currentDirectoryPath + "/../build/logid",
            exeDir + "/../../../build/logid",
        ]
        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    @discardableResult
    nonisolated private static func runProcess(_ path: String, args: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }

    func installDaemon() {
        guard let bin = findDaemonBinary() else {
            statusMessage = "logid binary not found — run `make` first"
            return
        }
        if !FileManager.default.fileExists(atPath: configURL.path) {
            saveAndReload()
        }
        let dir = plistURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>com.logid-c.agent</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(bin)</string>
                <string>--daemon</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <dict>
                <key>SuccessfulExit</key>
                <false/>
            </dict>
            <key>StandardOutPath</key>
            <string>\(logURL.path)</string>
            <key>StandardErrorPath</key>
            <string>\(errLogURL.path)</string>
        </dict>
        </plist>
        """
        do {
            try plist.write(to: plistURL, atomically: true, encoding: .utf8)
            _ = Self.runProcess("/bin/launchctl", args: ["unload", plistURL.path])
            let rc = Self.runProcess("/bin/launchctl", args: ["load", plistURL.path])
            statusMessage = rc == 0 ? "Daemon installed & started" : "Installed plist (launchctl exit \(rc))"
        } catch {
            statusMessage = "Install failed: \(error.localizedDescription)"
        }
        scheduleRefresh()
    }

    func uninstallDaemon() {
        if FileManager.default.fileExists(atPath: plistURL.path) {
            _ = Self.runProcess("/bin/launchctl", args: ["unload", plistURL.path])
            try? FileManager.default.removeItem(at: plistURL)
        }
        stopDaemonProcess()
        statusMessage = "Daemon uninstalled"
        scheduleRefresh()
    }

    func startDaemon() {
        if FileManager.default.fileExists(atPath: plistURL.path) {
            _ = Self.runProcess("/bin/launchctl", args: ["load", plistURL.path])
            _ = Self.runProcess("/bin/launchctl", args: ["start", "com.logid-c.agent"])
            statusMessage = "Daemon started"
        } else if let bin = findDaemonBinary() {
            let logDir = logURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: logURL.path) {
                FileManager.default.createFile(atPath: logURL.path, contents: nil)
            }
            if !FileManager.default.fileExists(atPath: errLogURL.path) {
                FileManager.default.createFile(atPath: errLogURL.path, contents: nil)
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: bin)
            proc.arguments = ["--daemon"]
            if let logOut = try? FileHandle(forWritingTo: logURL) {
                logOut.seekToEndOfFile()
                proc.standardOutput = logOut
            }
            if let logErr = try? FileHandle(forWritingTo: errLogURL) {
                logErr.seekToEndOfFile()
                proc.standardError = logErr
            }
            try? proc.run()
            statusMessage = "Daemon started"
        } else {
            statusMessage = "logid binary not found"
        }
        scheduleRefresh()
    }

    func stopDaemon() {
        if FileManager.default.fileExists(atPath: plistURL.path) {
            _ = Self.runProcess("/bin/launchctl", args: ["stop", "com.logid-c.agent"])
        }
        stopDaemonProcess()
        statusMessage = "Daemon stopped"
        scheduleRefresh()
    }

    func restartDaemon() {
        let oldPid: pid_t? = (try? String(contentsOfFile: "/tmp/logid-c.pid", encoding: .utf8))
            .flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        stopDaemonProcess()
        statusMessage = "Restarting daemon…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if let pid = oldPid {
                for _ in 0..<40 {
                    if kill(pid_t(pid), 0) != 0 { break }
                    Thread.sleep(forTimeInterval: 0.1)
                }
            } else {
                Thread.sleep(forTimeInterval: 0.5)
            }
            DispatchQueue.main.async {
                self?.startDaemon()
            }
        }
    }

    func requestPermissions(openPane: String? = nil) {
        if let bin = findDaemonBinary() {
            DispatchQueue.global(qos: .userInitiated).async {
                _ = Self.runProcess(bin, args: ["--request-permissions"])
            }
        }
        if let pane = openPane, let url = URL(string: pane) {
            NSWorkspace.shared.open(url)
        }
        statusMessage = "Requested macOS permissions"
    }

    private func stopDaemonProcess() {
        if let pidText = try? String(contentsOfFile: "/tmp/logid-c.pid", encoding: .utf8),
           let pid = Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)),
           pid > 1 {
            _ = kill(pid, SIGTERM)
        }
    }

    func refreshDaemonStatus() {
        var info = self.live
        info.daemonInstalled = FileManager.default.fileExists(atPath: plistURL.path)
        info.daemonBinaryPath = findDaemonBinary()
        info.daemonRunning = false
        if let pidText = try? String(contentsOfFile: "/tmp/logid-c.pid", encoding: .utf8),
           let pid = Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)),
           pid > 1, kill(pid, 0) == 0 {
            info.daemonRunning = true
        }
        self.live = info
    }

    private func scheduleRefresh() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.refreshDaemonStatus()
        }
    }

    func refreshLive() {
        refreshDaemonStatus()
        guard let bin = self.live.daemonBinaryPath else { return }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: bin)
            proc.arguments = ["--list"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = Pipe()
            try? proc.run()
            proc.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8) ?? ""

            DispatchQueue.main.async {
                guard let self else { return }
                var info = self.live
                for line in text.components(separatedBy: .newlines) {
                    if line.contains("[idx=") {
                        let isKeyboard = line.contains("(Keyboard)")
                        var devName = ""
                        if let r = line.range(of: "] ") {
                            let rest = String(line[r.upperBound...])
                            if let paren = rest.firstIndex(of: "(") {
                                devName = String(rest[..<paren]).trimmingCharacters(in: .whitespaces)
                            }
                        }
                        var bat: Int? = nil
                        var chg = false
                        if let batRange = line.range(of: "Battery: ") {
                            let after = line[batRange.upperBound...]
                            let digits = after.prefix(while: { $0.isNumber })
                            bat = Int(digits)
                            chg = after.contains("charging")
                        }
                        var transport = ""
                        if line.contains("Bluetooth") || line.contains("BLE") { transport = "BLE" }
                        else if line.contains("Bolt") { transport = "Bolt" }
                        else if line.contains("Unifying") { transport = "Unifying" }
                        else if line.contains("USB") { transport = "USB" }

                        if isKeyboard {
                            if !devName.isEmpty { info.keyboardName = devName }
                            info.keyboardBattery = bat
                            info.keyboardCharging = chg
                            info.keyboardTransport = transport
                        } else {
                            if !devName.isEmpty { info.name = devName }
                            info.battery = bat
                            info.charging = chg
                            info.transport = transport
                        }
                    } else if line.contains("DPI:") {
                        let digits = line.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
                        info.dpi = Int(digits)
                    }
                }
                self.live = info
            }
        }
    }
}
