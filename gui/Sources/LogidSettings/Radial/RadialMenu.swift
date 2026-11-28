import AppKit
import SwiftUI

struct RadialSlice: Identifiable, Equatable {
    var id: UUID = UUID()
    var label: String
    var action: String

    var symbol: String {
        switch action {
        case "mission_control": return "rectangle.3.group"
        case "app_expose":      return "macwindow.on.rectangle"
        case "space_next_loop": return "arrow.triangle.2.circlepath"
        case "space_left":      return "arrow.left.square"
        case "space_right":     return "arrow.right.square"
        case "screenshot":      return "camera.viewfinder"
        case "tile:left":       return "rectangle.lefthalf.inset.filled"
        case "tile:right":      return "rectangle.righthalf.inset.filled"
        case "tile:top":        return "rectangle.tophalf.inset.filled"
        case "tile:bottom":     return "rectangle.bottomhalf.inset.filled"
        case "tile:maximize":   return "arrow.up.left.and.arrow.down.right"
        case "tile:center":     return "rectangle.center.inset.filled"
        case "tile:restore":    return "arrow.uturn.backward.square"
        case "volume_mute":     return "speaker.slash.fill"
        case "volume_up":       return "speaker.wave.3.fill"
        case "volume_down":     return "speaker.wave.1.fill"
        case "media_play":      return "playpause.fill"
        case "media_next":      return "forward.fill"
        case "media_prev":      return "backward.fill"
        case "copy":            return "doc.on.doc"
        case "paste":           return "doc.on.clipboard"
        case "smartshift_toggle": return "dial.medium.fill"
        case "launchpad":       return "square.grid.3x3.fill"
        default:
            if action.hasPrefix("tile:") { return "rectangle.split.2x2" }
            if action.hasPrefix("bsp:")  { return "rectangle.3.group.fill" }
            if action.hasPrefix("exec:") { return "terminal.fill" }
            return "sparkles"
        }
    }

    static let defaults: [RadialSlice] = [
        RadialSlice(label: "Mission Ctrl", action: "mission_control"),
        RadialSlice(label: "Next Space",   action: "space_next_loop"),
        RadialSlice(label: "Screenshot",   action: "screenshot"),
        RadialSlice(label: "Tile Right",   action: "tile:right"),
        RadialSlice(label: "Maximize",     action: "tile:maximize"),
        RadialSlice(label: "Tile Left",    action: "tile:left"),
        RadialSlice(label: "Mute",         action: "volume_mute"),
        RadialSlice(label: "Play/Pause",   action: "media_play"),
    ]

    struct CatalogGroup {
        let title: String
        let items: [(label: String, action: String)]
    }

    static let catalogGroups: [CatalogGroup] = [
        CatalogGroup(title: "Spaces & Desktop", items: [
            ("Mission Control", "mission_control"),
            ("App Exposé",      "app_expose"),
            ("Cycle Spaces",    "space_next_loop"),
            ("Space Left",      "space_left"),
            ("Space Right",     "space_right"),
            ("Launchpad",       "launchpad"),
        ]),
        CatalogGroup(title: "Capture", items: [
            ("Screenshot",      "screenshot"),
        ]),
        CatalogGroup(title: "Window Tiling", items: [
            ("Tile Left",       "tile:left"),
            ("Tile Right",      "tile:right"),
            ("Top Half",        "tile:top"),
            ("Bottom Half",     "tile:bottom"),
            ("Maximize",        "tile:maximize"),
            ("Center Window",   "tile:center"),
            ("Restore Window",  "tile:restore"),
        ]),
        CatalogGroup(title: "Media & Audio", items: [
            ("Mute",            "volume_mute"),
            ("Volume Up",       "volume_up"),
            ("Volume Down",     "volume_down"),
            ("Play / Pause",    "media_play"),
            ("Next Track",      "media_next"),
            ("Prev Track",      "media_prev"),
        ]),
        CatalogGroup(title: "Quick Actions", items: [
            ("Copy (⌘C)",       "copy"),
            ("Paste (⌘V)",      "paste"),
            ("Toggle SmartShift", "smartshift_toggle"),
        ]),
    ]

    static var catalog: [(label: String, action: String)] {
        catalogGroups.flatMap(\.items)
    }
}

// MARK: - Radial Wedge Shape

private struct RadialWedge: Shape {
    let startAngle: Angle
    let endAngle: Angle
    let innerRadius: CGFloat
    let outerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addArc(center: center, radius: outerRadius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        p.addArc(center: center, radius: innerRadius, startAngle: endAngle, endAngle: startAngle, clockwise: true)
        p.closeSubpath()
        return p
    }
}

@MainActor
private final class RadialMenuModel: ObservableObject {
    @Published var hoveredIndex: Int? = nil
    @Published var appeared: Bool = false
}

// MARK: - Radial HUD View

private struct RadialMenuHUDView: View {
    let slices: [RadialSlice]
    @ObservedObject var model: RadialMenuModel
    let onSelect: (RadialSlice) -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let size: CGFloat = 336
    private let outerR: CGFloat = 132
    private let innerR: CGFloat = 46

    var body: some View {
        let count = max(1, slices.count)
        let step = 360.0 / Double(count)

        ZStack {
            // Frosted circular glass base
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: outerR * 2, height: outerR * 2)
                .overlay(
                    Circle()
                        .stroke(
                            scheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.12),
                            lineWidth: 1
                        )
                )
                .shadow(color: Color.black.opacity(scheme == .dark ? 0.45 : 0.24), radius: 22, y: 10)

            // Slices (hovered slice expands outward +5pt with crisp accent highlight)
            ForEach(Array(slices.enumerated()), id: \.element.id) { idx, slice in
                let startDeg = -90.0 + Double(idx) * step - step / 2.0
                let endDeg = startDeg + step
                let midRad = (startDeg + step / 2.0) * .pi / 180.0
                let isHot = model.hoveredIndex == idx
                let sliceOuter = isHot ? outerR + 5.0 : outerR - 3.0
                let labelR = (innerR + sliceOuter) * 0.5 + 2.0

                RadialWedge(
                    startAngle: .degrees(startDeg + 1.0),
                    endAngle: .degrees(endDeg - 1.0),
                    innerRadius: innerR + 3,
                    outerRadius: sliceOuter
                )
                .fill(
                    isHot
                        ? Color.accentColor.opacity(0.92)
                        : Color.primary.opacity(scheme == .dark ? 0.06 : 0.035)
                )
                .overlay(
                    RadialWedge(
                        startAngle: .degrees(startDeg + 1.0),
                        endAngle: .degrees(endDeg - 1.0),
                        innerRadius: innerR + 3,
                        outerRadius: sliceOuter
                    )
                    .stroke(isHot ? Color.white.opacity(0.28) : Color.clear, lineWidth: 1)
                )
                .shadow(color: isHot ? Color.accentColor.opacity(0.32) : .clear, radius: 8, y: 2)
                .animation(reduceMotion ? nil : .spring(response: 0.16, dampingFraction: 0.78), value: isHot)

                VStack(spacing: 3) {
                    Image(systemName: slice.symbol)
                        .font(.system(size: isHot ? 17.5 : 15, weight: .semibold))
                        .foregroundStyle(isHot ? Color.white : Color.primary.opacity(0.88))
                    Text(slice.label)
                        .font(.system(size: 9.5, weight: isHot ? .semibold : .medium))
                        .foregroundStyle(isHot ? Color.white.opacity(0.95) : Color.primary.opacity(0.72))
                        .lineLimit(1)
                        .frame(maxWidth: 66)
                }
                .position(
                    x: size / 2.0 + cos(midRad) * labelR,
                    y: size / 2.0 + sin(midRad) * labelR
                )
                .allowsHitTesting(false)
            }

            // Directional pointer dot on center hub rim toward active slice
            if let idx = model.hoveredIndex, slices.indices.contains(idx) {
                let midRad = (-90.0 + Double(idx) * step) * .pi / 180.0
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 7, height: 7)
                    .position(
                        x: size / 2.0 + cos(midRad) * (innerR + 1.5),
                        y: size / 2.0 + sin(midRad) * (innerR + 1.5)
                    )
                    .allowsHitTesting(false)
            }

            // Center hub showing full active slice label + key badge
            Circle()
                .fill(scheme == .dark ? Color(white: 0.13).opacity(0.96) : Color(white: 0.99).opacity(0.97))
                .frame(width: innerR * 2, height: innerR * 2)
                .overlay(
                    Circle()
                        .stroke(
                            model.hoveredIndex != nil
                                ? Color.accentColor.opacity(0.45)
                                : (scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)),
                            lineWidth: 1.25
                        )
                )
                .overlay(
                    VStack(spacing: 2) {
                        if let idx = model.hoveredIndex, slices.indices.contains(idx) {
                            Image(systemName: slices[idx].symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                            Text(slices[idx].label)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .frame(maxWidth: innerR * 1.75)
                            Text("Key \(idx + 1)")
                                .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text("Cancel")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                )
        }
        .frame(width: size, height: size)
        .scaleEffect(model.appeared ? 1.0 : 0.86)
        .opacity(model.appeared ? 1.0 : 0.0)
        .animation(reduceMotion ? nil : .spring(response: 0.16, dampingFraction: 0.80), value: model.appeared)
        .contentShape(Circle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let pt):
                let next = sliceIndex(at: pt, count: count)
                if next != model.hoveredIndex {
                    model.hoveredIndex = next
                    if next != nil {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    }
                }
            case .ended:
                model.hoveredIndex = nil
            }
        }
        .onTapGesture {
            if let idx = model.hoveredIndex, slices.indices.contains(idx) {
                onSelect(slices[idx])
            } else {
                onCancel()
            }
        }
    }

    private func sliceIndex(at pt: CGPoint, count: Int) -> Int? {
        let dx = pt.x - size / 2.0
        let dy = pt.y - size / 2.0
        let dist = hypot(dx, dy)
        guard dist >= innerR && dist <= outerR + 18 else { return nil }
        var deg = atan2(dy, dx) * 180.0 / .pi + 90.0
        let step = 360.0 / Double(count)
        deg += step / 2.0
        while deg < 0 { deg += 360.0 }
        while deg >= 360.0 { deg -= 360.0 }
        return Int(deg / step) % count
    }
}

// MARK: - Floating Borderless Panel Controller

@MainActor
final class RadialMenuController: NSObject {
    static let shared = RadialMenuController()

    private var panel: NSPanel?
    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?
    private var slices: [RadialSlice] = RadialSlice.defaults
    private let model = RadialMenuModel()

    func start() {
        slices = Self.loadSlicesFromConfig()
        model.hoveredIndex = nil
        model.appeared = false
        let hudSize: CGFloat = 336
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        let vis = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var ox = mouse.x - hudSize / 2.0
        var oy = mouse.y - hudSize / 2.0
        ox = min(max(ox, vis.minX + 4), vis.maxX - hudSize - 4)
        oy = min(max(oy, vis.minY + 4), vis.maxY - hudSize - 4)

        let p = NSPanel(
            contentRect: NSRect(x: ox, y: oy, width: hudSize, height: hudSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.ignoresMouseEvents = false

        let root = RadialMenuHUDView(
            slices: slices,
            model: model,
            onSelect: { [weak self] slice in self?.executeAndExit(slice) },
            onCancel: { [weak self] in self?.dismissAndExit() }
        )
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(x: 0, y: 0, width: hudSize, height: hudSize)
        p.contentView = hosting
        p.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        self.panel = p

        DispatchQueue.main.async {
            self.model.appeared = true
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self else { return ev }
            if ev.keyCode == 53 { // Esc
                self.dismissAndExit()
                return nil
            }
            if let ch = ev.charactersIgnoringModifiers, let num = Int(ch), num >= 1 && num <= self.slices.count {
                self.executeAndExit(self.slices[num - 1])
                return nil
            }
            return ev
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dismissAndExit()
        }
    }

    private func cleanupMonitors() {
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        panel?.orderOut(nil)
        panel = nil
    }

    private func dismissAndExit() {
        cleanupMonitors()
        exit(0)
    }

    private func executeAndExit(_ slice: RadialSlice) {
        cleanupMonitors()

        if slice.action == "screenshot" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                ScreenshotOverlayController.shared.start()
            }
            return
        }

        NSApp.hide(nil)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.04) {
            Self.runAction(slice.action)
            exit(0)
        }
    }

    nonisolated private static func findLogidBinary() -> String? {
        let exeDir = Bundle.main.executableURL?.deletingLastPathComponent().path ?? ""
        let candidates = [
            exeDir + "/logid",
            "/Applications/Logid.app/Contents/MacOS/logid",
            "/usr/local/bin/logid",
            exeDir + "/../../../build/logid",
        ]
        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    nonisolated private static func runAction(_ action: String) {
        if action.hasPrefix("exec:") {
            let cmd = String(action.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            guard !cmd.isEmpty else { return }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/sh")
            proc.arguments = ["-c", cmd]
            try? proc.run()
            return
        }
        guard let bin = findLogidBinary() else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        if action.hasPrefix("tile:") {
            proc.arguments = ["--tile", String(action.dropFirst(5))]
        } else if action.hasPrefix("bsp:") {
            proc.arguments = ["--bsp", String(action.dropFirst(4))]
        } else {
            proc.arguments = ["--action", action]
        }
        try? proc.run()
        proc.waitUntilExit()
    }

    static func loadSlicesFromConfig() -> [RadialSlice] {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/logid-c/config.ini")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return RadialSlice.defaults
        }
        var section = ""
        var parsed: [(Int, RadialSlice)] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
                section = String(line[line.index(after: line.startIndex)..<end]).trimmingCharacters(in: .whitespaces).lowercased()
                continue
            }
            guard section == "radial", let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces).lowercased()
            var val = String(line[line.index(after: eq)...])
            if let hash = val.firstIndex(where: { $0 == "#" || $0 == ";" }) {
                val = String(val[..<hash])
            }
            val = val.trimmingCharacters(in: .whitespaces)
            if key.hasPrefix("slice_"), let idx = Int(key.dropFirst(6)) {
                let parts = val.split(separator: "|", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty {
                    parsed.append((idx, RadialSlice(label: parts[0], action: parts[1])))
                }
            }
        }
        let sorted = parsed.sorted(by: { $0.0 < $1.0 }).map(\.1)
        return sorted.isEmpty ? RadialSlice.defaults : sorted
    }
}
