import SwiftUI

struct ActionPicker: View {
    let title: String
    @Binding var selection: String

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(ActionCatalog.all, id: \.id) { item in
                Text(item.label).tag(item.id)
            }
        }
        .pickerStyle(.menu)
    }
}

struct KeycapBadge: View {
    let text: String
    var minWidth: CGFloat? = nil

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .frame(minWidth: minWidth)
            .padding(.horizontal, minWidth == nil ? 6 : 3)
            .padding(.vertical, 2)
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.secondary.opacity(0.28), lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

struct SettingsIconBadge: View {
    let symbol: String
    let color: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(color.gradient)
                .frame(width: 28, height: 28)
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

// MARK: - 1. Mouse Tab
struct MouseTabView: View {
    @ObservedObject var store: ConfigStore
    private let dpiPresets: [Double] = [800, 1200, 1600, 2400, 4000]

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(symbol: "computermouse.fill", color: .blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.live.name)
                            .font(.headline)
                        Text(store.live.transport.isEmpty ? "HID++ 2.0" : "\(store.live.transport) · HID++ 2.0")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let bat = store.live.battery {
                        Label("\(bat)%", systemImage: store.live.charging ? "battery.100.bolt" : "battery.75")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(bat <= 20 ? .red : .secondary)
                    }
                    Button("Refresh") { store.refreshLive() }
                        .controlSize(.small)
                }
            } header: {
                Text("Connected Device")
            }

            Section("Tracking & SmartShift") {
                LabeledContent("Pointer Speed (DPI)") {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { store.config.dpi },
                                set: { store.config.dpi = ($0 / 100.0).rounded() * 100.0 }
                            ),
                            in: 200...8000
                        )
                        .frame(width: 190)
                        Text("\(Int(store.config.dpi))")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                LabeledContent("DPI Presets") {
                    HStack(spacing: 6) {
                        ForEach(dpiPresets, id: \.self) { preset in
                            Button("\(Int(preset))") {
                                store.config.dpi = preset
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(Int(store.config.dpi) == Int(preset) ? .accentColor : nil)
                        }
                    }
                }

                Picker("SmartShift Mode", selection: $store.config.smartshiftMode) {
                    Text("Ratchet").tag("ratchet")
                    Text("Free-Spin").tag("freespin")
                }
                .pickerStyle(.segmented)

                LabeledContent("Auto-Disengage Threshold") {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { store.config.smartshiftThreshold },
                                set: { store.config.smartshiftThreshold = ($0 / 5.0).rounded() * 5.0 }
                            ),
                            in: 1...255
                        )
                        .frame(width: 190)
                        Text(Int(store.config.smartshiftThreshold) == 255 ? "Off" : "\(Int(store.config.smartshiftThreshold))")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                .disabled(store.config.smartshiftMode == "freespin")
                .opacity(store.config.smartshiftMode == "freespin" ? 0.5 : 1.0)
            }

            Section("Scroll & Thumb Wheel") {
                Toggle("Invert Mouse Scroll (Hardware)", isOn: $store.config.invertScroll)
                Toggle("Hi-Res Wheel Multiplier", isOn: $store.config.hires)
                Picker("Thumb Wheel Action", selection: $store.config.thumbwheelMode) {
                    Text("Volume Up / Down").tag("volume")
                    Text("Horizontal Scroll").tag("horizontal")
                }
                Toggle("Invert Thumb Wheel", isOn: $store.config.invertThumbwheel)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 2. Gestures Tab (Spatial Diagram)
struct GesturesTabView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section("Thumb Gesture Pad — Spatial Mapping") {
                VStack(spacing: 10) {
                    // Top (Up)
                    VStack(spacing: 4) {
                        Label("Swipe Up", systemImage: "arrow.up")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ActionPicker(title: "", selection: $store.config.gestureUp)
                            .labelsHidden()
                            .frame(width: 175)
                    }

                    // Middle Row: Left — [Visual Pad] — Right
                    HStack(spacing: 14) {
                        VStack(alignment: .trailing, spacing: 4) {
                            Label("Swipe Left", systemImage: "arrow.left")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.gestureLeft)
                                .labelsHidden()
                                .frame(width: 160)
                        }

                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                                )
                            VStack(spacing: 3) {
                                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(Color.accentColor)
                                Text("Thumb Pad")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 108, height: 74)

                        VStack(alignment: .leading, spacing: 4) {
                            Label("Swipe Right", systemImage: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.gestureRight)
                                .labelsHidden()
                                .frame(width: 160)
                        }
                    }

                    // Bottom (Down)
                    VStack(spacing: 4) {
                        ActionPicker(title: "", selection: $store.config.gestureDown)
                            .labelsHidden()
                            .frame(width: 175)
                        Label("Swipe Down", systemImage: "arrow.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            Section("Gesture Click & Sensitivity") {
                ActionPicker(title: "Short Click Action", selection: $store.config.gestureClick)
                HStack {
                    Text("Swipe Threshold")
                    Spacer()
                    Slider(value: $store.config.gestureThreshold, in: 10...200, step: 10)
                        .frame(width: 220)
                    Text("\(Int(store.config.gestureThreshold)) px")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 3. Buttons Tab (Hero Spatial Mouse Diagram + Gesture D-Pad)
private struct MXMasterSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Sculpted MX Master top-down silhouette with left ergonomic thumb wing
        p.move(to: CGPoint(x: w * 0.52, y: h * 0.02))
        // Right front shoulder -> right side
        p.addCurve(
            to: CGPoint(x: w * 0.90, y: h * 0.24),
            control1: CGPoint(x: w * 0.78, y: h * 0.02),
            control2: CGPoint(x: w * 0.90, y: h * 0.11)
        )
        // Right side -> lower right palm
        p.addCurve(
            to: CGPoint(x: w * 0.85, y: h * 0.78),
            control1: CGPoint(x: w * 0.92, y: h * 0.46),
            control2: CGPoint(x: w * 0.92, y: h * 0.65)
        )
        // Bottom palm arch
        p.addCurve(
            to: CGPoint(x: w * 0.22, y: h * 0.82),
            control1: CGPoint(x: w * 0.74, y: h * 0.99),
            control2: CGPoint(x: w * 0.34, y: h * 0.99)
        )
        // Left thumb wing flare
        p.addCurve(
            to: CGPoint(x: w * 0.06, y: h * 0.64),
            control1: CGPoint(x: w * 0.10, y: h * 0.76),
            control2: CGPoint(x: w * 0.04, y: h * 0.72)
        )
        // Thumb recess -> left front shoulder
        p.addCurve(
            to: CGPoint(x: w * 0.16, y: h * 0.24),
            control1: CGPoint(x: w * 0.08, y: h * 0.52),
            control2: CGPoint(x: w * 0.14, y: h * 0.38)
        )
        // Left front shoulder -> top center
        p.addCurve(
            to: CGPoint(x: w * 0.52, y: h * 0.02),
            control1: CGPoint(x: w * 0.18, y: h * 0.09),
            control2: CGPoint(x: w * 0.32, y: h * 0.02)
        )
        p.closeSubpath()
        return p
    }
}

enum MouseBtnID: String, CaseIterable {
    case thumbWheel, forward, back
    case middle, modeShift, gesture

    var color: Color {
        switch self {
        case .thumbWheel: return .cyan
        case .forward:    return .blue
        case .back:       return .indigo
        case .middle:     return .gray
        case .modeShift:  return .orange
        case .gesture:    return .pink
        }
    }
}

enum MouseDiagramGeometry {
    static let mouseSize = CGSize(width: 178, height: 320)
    static let columnWidth: CGFloat = 200
    static let lineStartGap: CGFloat = 8

    /// Exact center of each physical button hotspot in mouse-local coordinates (178 × 320).
    static func localHotspotCenter(for id: MouseBtnID) -> CGPoint {
        switch id {
        case .middle:     return CGPoint(x: 92, y: 58)
        case .modeShift:  return CGPoint(x: 92, y: 114)
        case .thumbWheel: return CGPoint(x: 27, y: 114)
        case .forward:    return CGPoint(x: 23, y: 160)
        case .back:       return CGPoint(x: 21, y: 196)
        case .gesture:    return CGPoint(x: 26, y: 236)
        }
    }

    static func hotspotCenter(for id: MouseBtnID, in mouseRect: CGRect) -> CGPoint {
        let local = localHotspotCenter(for: id)
        return CGPoint(x: mouseRect.minX + local.x, y: mouseRect.minY + local.y)
    }

    static func mouseRect(in containerSize: CGSize) -> CGRect {
        CGRect(
            x: (containerSize.width - mouseSize.width) * 0.5,
            y: (containerSize.height - mouseSize.height) * 0.5,
            width: mouseSize.width,
            height: mouseSize.height
        )
    }

    /// Returns single-bend (max 3 points) leader line from control edge to exact hotspot center.
    static func leaderLinePoints(for id: MouseBtnID, in containerSize: CGSize) -> [CGPoint] {
        let mRect = mouseRect(in: containerSize)
        let end = hotspotCenter(for: id, in: mRect)
        let leftStart = columnWidth + lineStartGap
        let rightStart = containerSize.width - columnWidth - lineStartGap
        let midY = containerSize.height * 0.5

        let row1Y = midY - 100
        let row2Y = midY + 4
        let row3Y = midY + 108

        switch id {
        case .thumbWheel:
            let start = CGPoint(x: leftStart, y: row1Y)
            let bend = CGPoint(x: start.x + (end.x - start.x) * 0.45, y: end.y)
            return [start, bend, end]
        case .forward:
            let start = CGPoint(x: leftStart, y: row2Y)
            let bend = CGPoint(x: start.x + (end.x - start.x) * 0.45, y: end.y)
            return [start, bend, end]
        case .back:
            let start = CGPoint(x: leftStart, y: row3Y)
            let bend = CGPoint(x: start.x + (end.x - start.x) * 0.45, y: end.y)
            return [start, bend, end]
        case .middle:
            let start = CGPoint(x: rightStart, y: row1Y)
            let bend = CGPoint(x: start.x + (end.x - start.x) * 0.45, y: end.y)
            return [start, bend, end]
        case .modeShift:
            let start = CGPoint(x: rightStart, y: row2Y)
            let bend = CGPoint(x: start.x + (end.x - start.x) * 0.45, y: end.y)
            return [start, bend, end]
        case .gesture:
            // Single bend from right row down/up to hotspot's y, then straight across to thumb rest
            let start = CGPoint(x: rightStart, y: row3Y)
            let bend = CGPoint(x: rightStart, y: end.y)
            return [start, bend, end]
        }
    }

    /// Verifies all 6 hotspots exist inside mouseRect and each leader line ends at its exact hotspot center.
    static func runSelfTest() -> Bool {
        let containerSize = CGSize(width: 600, height: 376)
        let mRect = mouseRect(in: containerSize)
        guard MouseBtnID.allCases.count == 6 else { return false }

        for id in MouseBtnID.allCases {
            let center = hotspotCenter(for: id, in: mRect)
            guard mRect.contains(center) else {
                fputs("FAIL: hotspot \(id) outside mouseRect\n", stderr)
                return false
            }
            let pts = leaderLinePoints(for: id, in: containerSize)
            guard pts.count >= 2, pts.count <= 3, let endpoint = pts.last else {
                fputs("FAIL: leader line for \(id) invalid point count \(pts.count)\n", stderr)
                return false
            }
            guard abs(endpoint.x - center.x) < 0.001, abs(endpoint.y - center.y) < 0.001 else {
                fputs("FAIL: leader line endpoint \(endpoint) != hotspot center \(center) for \(id)\n", stderr)
                return false
            }
            if id == .gesture {
                for p in pts where p.y > mRect.maxY {
                    fputs("FAIL: gesture line dropped below mouse bounding box\n", stderr)
                    return false
                }
            }
        }
        print("OK: all 6 Buttons tab hotspots and leader line endpoints verified")
        return true
    }
}

struct ButtonsTabView: View {
    @ObservedObject var store: ConfigStore
    var onOpenGestures: () -> Void = {}
    @State private var hoveredButton: MouseBtnID? = nil
    @State private var selectedButton: MouseBtnID? = nil

    private var isConnected: Bool {
        store.live.name != "No device detected"
    }

    private var shortModelName: String {
        guard isConnected else { return "MX Master" }
        return store.live.name
            .replacingOccurrences(of: "Logitech ", with: "")
            .replacingOccurrences(of: "Wireless Mouse ", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private func isAssigned(_ value: String) -> Bool {
        !value.isEmpty && value != "none"
    }

    private func actionLabel(for id: String) -> String {
        if id == "horizontal" || id == "default" { return "Horizontal Scroll" }
        if id == "volume" { return "System Volume" }
        return ActionCatalog.all.first(where: { $0.id == id })?.label ?? id
    }

    private func actionSymbol(for id: String) -> String {
        switch id {
        case "none":              return "minus.circle"
        case "volume", "volume_up", "volume_down": return "speaker.wave.2.fill"
        case "volume_mute":       return "speaker.slash.fill"
        case "default", "horizontal": return "arrow.left.and.right"
        case "browser_back":      return "arrow.backward"
        case "browser_forward":   return "arrow.forward"
        case "mission_control":   return "rectangle.3.group"
        case "app_expose":        return "rectangle.grid.2x2"
        case "launchpad":         return "square.grid.3x3.fill"
        case "space_left":        return "arrow.left.to.line"
        case "space_right":       return "arrow.right.to.line"
        case "space_next_loop":   return "arrow.triangle.2.circlepath"
        case "smartshift_toggle": return "dial.low"
        case "middle_click":      return "computermouse"
        case "media_play":        return "playpause.fill"
        case "media_next":        return "forward.fill"
        case "media_prev":        return "backward.fill"
        case "copy":              return "doc.on.doc"
        case "paste":             return "clipboard"
        default:                  return "bolt.fill"
        }
    }

    private func resetButtonDefaults() {
        let def = LogidConfig()
        store.config.thumbwheelMode = def.thumbwheelMode
        store.config.btnForward = def.btnForward
        store.config.btnBack = def.btnBack
        store.config.btnMiddle = def.btnMiddle
        store.config.btnModeShift = def.btnModeShift
        store.config.gestureClick = def.gestureClick
    }

    var body: some View {
        Form {
            Section {
                ZStack {
                    // 1. Mouse body silhouette (behind leader lines so gesture line passes cleanly over body)
                    mouseBodySilhouette
                        .frame(width: MouseDiagramGeometry.mouseSize.width, height: MouseDiagramGeometry.mouseSize.height)
                        .opacity(isConnected ? 1.0 : 0.45)

                    // 2. Leader lines (above mouse body, below watermark & hotspots)
                    leaderLinesCanvas

                    // 3. Watermark + Hotspots (drawn on top of mouse body & leader lines)
                    mouseHotspotsOverlay
                        .frame(width: MouseDiagramGeometry.mouseSize.width, height: MouseDiagramGeometry.mouseSize.height)
                        .opacity(isConnected ? 1.0 : 0.45)

                    // 4. Left & Right Control Columns
                    HStack(alignment: .center, spacing: 0) {
                        // Left Column (right-aligned label & pill, fixed 200pt width)
                        VStack(alignment: .trailing, spacing: 54) {
                            buttonControl(
                                id: .thumbWheel,
                                title: "Thumb Wheel",
                                value: store.config.thumbwheelMode,
                                alignRight: true,
                                options: [
                                    ("horizontal", "Horizontal Scroll"),
                                    ("volume", "System Volume"),
                                ],
                                selection: $store.config.thumbwheelMode
                            )

                            buttonControl(
                                id: .forward,
                                title: "Forward Button",
                                value: store.config.btnForward,
                                alignRight: true,
                                options: ActionCatalog.all,
                                selection: $store.config.btnForward
                            )

                            buttonControl(
                                id: .back,
                                title: "Back Button",
                                value: store.config.btnBack,
                                alignRight: true,
                                options: ActionCatalog.all,
                                selection: $store.config.btnBack
                            )
                        }
                        .frame(width: MouseDiagramGeometry.columnWidth, alignment: .trailing)

                        Spacer(minLength: 10)

                        Color.clear
                            .frame(width: MouseDiagramGeometry.mouseSize.width, height: MouseDiagramGeometry.mouseSize.height)
                            .allowsHitTesting(false)

                        Spacer(minLength: 10)

                        // Right Column (left-aligned label & pill, fixed 200pt width)
                        VStack(alignment: .leading, spacing: 54) {
                            buttonControl(
                                id: .middle,
                                title: "Middle Click (Wheel)",
                                value: store.config.btnMiddle,
                                alignRight: false,
                                options: ActionCatalog.all,
                                selection: $store.config.btnMiddle
                            )

                            buttonControl(
                                id: .modeShift,
                                title: "Mode Shift (SmartShift)",
                                value: store.config.btnModeShift,
                                alignRight: false,
                                options: ActionCatalog.all,
                                selection: $store.config.btnModeShift
                            )

                            buttonControl(
                                id: .gesture,
                                title: "Gesture Button (Click)",
                                value: store.config.gestureClick,
                                alignRight: false,
                                options: ActionCatalog.all,
                                selection: $store.config.gestureClick
                            )
                        }
                        .frame(width: MouseDiagramGeometry.columnWidth, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 376)
            } header: {
                HStack(spacing: 6) {
                    Text("MX MASTER BUTTON MAPPING")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(isConnected ? shortModelName : "MX Master not connected")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button("Reset to defaults") {
                        withAnimation { resetButtonDefaults() }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            } footer: {
                HStack {
                    Spacer()
                    Button {
                        onOpenGestures()
                    } label: {
                        Text("Swipe actions are in Gestures →")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                    }
                }
                .padding(.top, 2)
            }
        }
        .formStyle(.grouped)
    }

    private var mouseBodySilhouette: some View {
        ZStack {
            // Sculpted MX Master body
            MXMasterSilhouette()
                .fill(
                    LinearGradient(
                        colors: [Color(nsColor: .controlBackgroundColor), Color(nsColor: .underPageBackgroundColor)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    MXMasterSilhouette()
                        .stroke(Color.primary.opacity(0.24), lineWidth: 1.25)
                )
                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)

            // Top center split line between left and right click buttons
            Path { p in
                p.move(to: CGPoint(x: 92, y: 6))
                p.addLine(to: CGPoint(x: 92, y: 98))
            }
            .stroke(Color.primary.opacity(0.14), lineWidth: 1)
        }
    }

    private var mouseHotspotsOverlay: some View {
        ZStack {
            // Short model name watermark on palm (above leader lines)
            Text(shortModelName)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary.opacity(0.75))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color(nsColor: .underPageBackgroundColor).opacity(0.85), in: Capsule())
                .lineLimit(1)
                .offset(x: 4, y: 52)

            // 1. Middle Click (Top Scroll Wheel — grey)
            mouseHotspot(id: .middle, assigned: isAssigned(store.config.btnMiddle)) {
                Capsule()
                    .frame(width: 18, height: 46)
                    .overlay(
                        Capsule()
                            .stroke(Color.primary.opacity(0.22), lineWidth: 0.75)
                    )
            }
            .position(MouseDiagramGeometry.localHotspotCenter(for: .middle))

            // 2. Mode Shift (Below Scroll Wheel — orange)
            mouseHotspot(id: .modeShift, assigned: isAssigned(store.config.btnModeShift)) {
                Capsule().frame(width: 11, height: 22)
            }
            .position(MouseDiagramGeometry.localHotspotCenter(for: .modeShift))

            // 3. Thumb Wheel (Upper-left ridge — cyan)
            mouseHotspot(id: .thumbWheel, assigned: true) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).frame(width: 10, height: 34)
            }
            .position(MouseDiagramGeometry.localHotspotCenter(for: .thumbWheel))

            // 4. Forward Button (Left side upper — blue)
            mouseHotspot(id: .forward, assigned: isAssigned(store.config.btnForward)) {
                Capsule().frame(width: 8, height: 24)
            }
            .position(MouseDiagramGeometry.localHotspotCenter(for: .forward))

            // 5. Back Button (Left side lower — indigo)
            mouseHotspot(id: .back, assigned: isAssigned(store.config.btnBack)) {
                Capsule().frame(width: 8, height: 24)
            }
            .position(MouseDiagramGeometry.localHotspotCenter(for: .back))

            // 6. Gesture Button (Thumb-rest wing — pink/magenta large circle)
            mouseHotspot(id: .gesture, assigned: isAssigned(store.config.gestureClick)) {
                Circle().frame(width: 18, height: 18)
            }
            .position(MouseDiagramGeometry.localHotspotCenter(for: .gesture))
        }
    }

    private func mouseHotspot<S: View>(
        id: MouseBtnID,
        assigned: Bool,
        @ViewBuilder shape: () -> S
    ) -> some View {
        let isHot = hoveredButton == id || selectedButton == id
        let baseColor = assigned ? id.color : Color.secondary

        return ZStack {
            Circle()
                .stroke(baseColor.opacity(isHot ? 0.55 : 0), lineWidth: 2.5)
                .frame(width: 24, height: 24)
                .scaleEffect(isHot ? 1.25 : 0.9)
            shape()
                .foregroundStyle(isHot ? baseColor : baseColor.opacity(assigned ? 0.88 : 0.32))
                .scaleEffect(isHot ? 1.12 : 1.0)
        }
        .frame(minWidth: 24, minHeight: 24)
        .contentShape(Circle())
        .animation(.easeInOut(duration: 0.14), value: isHot)
        .onHover { hovering in
            hoveredButton = hovering ? id : (hoveredButton == id ? nil : hoveredButton)
        }
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.14)) {
                selectedButton = (selectedButton == id) ? nil : id
            }
        }
    }

    private var leaderLinesCanvas: some View {
        GeometryReader { geo in
            Canvas { ctx, _ in
                for id in MouseBtnID.allCases {
                    let assigned: Bool = {
                        switch id {
                        case .thumbWheel: return true
                        case .forward:    return isAssigned(store.config.btnForward)
                        case .back:       return isAssigned(store.config.btnBack)
                        case .middle:     return isAssigned(store.config.btnMiddle)
                        case .modeShift:  return isAssigned(store.config.btnModeShift)
                        case .gesture:    return isAssigned(store.config.gestureClick)
                        }
                    }()

                    let pts = MouseDiagramGeometry.leaderLinePoints(for: id, in: geo.size)
                    guard pts.count >= 2, let end = pts.last else { continue }

                    let isHot = hoveredButton == id || selectedButton == id
                    let opacity: Double = isHot ? 0.90 : (assigned ? 0.50 : 0.30)
                    let strokeColor = (assigned ? id.color : Color.secondary).opacity(opacity)

                    var path = Path()
                    path.move(to: pts[0])
                    for p in pts.dropFirst() {
                        path.addLine(to: p)
                    }
                    ctx.stroke(path, with: .color(strokeColor), lineWidth: isHot ? 1.5 : 1.0)

                    // Single dot at the hotspot center
                    let dotRect = CGRect(x: end.x - 2.5, y: end.y - 2.5, width: 5, height: 5)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(strokeColor))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func buttonControl(
        id: MouseBtnID,
        title: String,
        value: String,
        alignRight: Bool,
        options: [(id: String, label: String)],
        selection: Binding<String>
    ) -> some View {
        let assigned = isAssigned(value)
        let isHot = hoveredButton == id || selectedButton == id

        return VStack(alignment: alignRight ? .trailing : .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isHot ? Color.primary : Color.secondary)

            // Visible rounded pill with fixed 24pt icon slot and always-visible chevron
            HStack(spacing: 4) {
                Image(systemName: actionSymbol(for: value))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(assigned ? id.color : .secondary)
                    .frame(width: 24, alignment: .center)
                Text(actionLabel(for: value))
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(assigned ? .primary : .secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary.opacity(isHot ? 0.95 : 0.55))
            }
            .padding(.leading, 4)
            .padding(.trailing, 9)
            .padding(.vertical, 5)
            .frame(width: MouseDiagramGeometry.columnWidth)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHot ? id.color.opacity(0.09) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(
                        isHot ? id.color.opacity(0.65) : Color.primary.opacity(0.16),
                        lineWidth: isHot ? 1.15 : 0.8
                    )
            )
            .overlay {
                Menu {
                    ForEach(options, id: \.id) { opt in
                        Button {
                            selection.wrappedValue = opt.id
                        } label: {
                            if opt.id == value {
                                Label(opt.label, systemImage: "checkmark")
                            } else {
                                Text(opt.label)
                            }
                        }
                    }
                } label: {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
            }
        }
        .onHover { hovering in
            hoveredButton = hovering ? id : (hoveredButton == id ? nil : hoveredButton)
        }
    }
}

// MARK: - 4. Keyboard Tab
struct MXKeySpec: Identifiable {
    let id: String          // config key in [mx_keys_remap]
    let shortLabel: String  // compact keycap label
    let title: String       // full UI name
    let isNumpad: Bool
}

private let mxKeysTopRow: [MXKeySpec] = [
    MXKeySpec(id: "brightness_down", shortLabel: "F1",  title: "Brightness Down Key", isNumpad: false),
    MXKeySpec(id: "brightness_up",   shortLabel: "F2",  title: "Brightness Up Key",   isNumpad: false),
    MXKeySpec(id: "backlight_down",  shortLabel: "F3",  title: "Backlight Down Key",  isNumpad: false),
    MXKeySpec(id: "backlight_up",    shortLabel: "F4",  title: "Backlight Up Key",    isNumpad: false),
    MXKeySpec(id: "dictation",       shortLabel: "F5",  title: "Dictation Key",       isNumpad: false),
    MXKeySpec(id: "emoji",           shortLabel: "F6",  title: "Emoji Key",           isNumpad: false),
    MXKeySpec(id: "mic_mute",        shortLabel: "F7",  title: "Mic Mute Key",        isNumpad: false),
    MXKeySpec(id: "prev_track",      shortLabel: "F8",  title: "Previous Track Key",  isNumpad: false),
    MXKeySpec(id: "play_pause",      shortLabel: "F9",  title: "Play/Pause Key",      isNumpad: false),
    MXKeySpec(id: "next_track",      shortLabel: "F10", title: "Next Track Key",      isNumpad: false),
    MXKeySpec(id: "mute",            shortLabel: "F11", title: "Mute Key",            isNumpad: false),
    MXKeySpec(id: "volume_down",     shortLabel: "F12", title: "Volume Down Key",     isNumpad: false),
    MXKeySpec(id: "volume_up",       shortLabel: "Vol+",title: "Volume Up Key",       isNumpad: false),
    MXKeySpec(id: "calculator",      shortLabel: "Calc",title: "Calculator Key",      isNumpad: true),
    MXKeySpec(id: "screen_capture",  shortLabel: "Cap", title: "Screen Capture Key",  isNumpad: true),
    MXKeySpec(id: "look_up",         shortLabel: "Find",title: "Look Up Key",         isNumpad: true),
    MXKeySpec(id: "lock",            shortLabel: "Lock",title: "Lock Key",            isNumpad: true),
]

struct KeyboardTabView: View {
    @ObservedObject var store: ConfigStore
    @State private var selectedKeyID: String = "mic_mute"

    private func disableKeyBinding(_ mask: Int) -> Binding<Bool> {
        Binding(
            get: { (store.config.disableKeysMask & mask) != 0 },
            set: { enabled in
                if enabled { store.config.disableKeysMask |= mask }
                else { store.config.disableKeysMask &= ~mask }
            }
        )
    }

    private func actionMode(for keyID: String) -> String {
        guard let val = store.config.mxKeysRemap[keyID], !val.isEmpty, val != "none" else {
            return "native"
        }
        return val.hasPrefix("exec:") ? "exec" : val
    }

    private func actionIcon(for keyID: String) -> String? {
        let mode = actionMode(for: keyID)
        switch mode {
        case "native": return nil
        case "exec": return "terminal.fill"
        case "launchpad": return "square.grid.3x3.fill"
        case "mission_control": return "rectangle.3.group"
        default: return "bolt.fill"
        }
    }

    private func actionSummary(for keyID: String) -> String {
        let mode = actionMode(for: keyID)
        switch mode {
        case "native": return "Native function"
        case "exec": return "Run Shell Command"
        default: return ActionCatalog.all.first(where: { $0.id == mode })?.label ?? mode
        }
    }

    private func keyCap(_ key: MXKeySpec) -> some View {
        let isSelected = selectedKeyID == key.id
        let icon = actionIcon(for: key.id)
        let isCustomized = icon != nil
        return Button {
            withAnimation(.easeInOut(duration: 0.12)) {
                selectedKeyID = key.id
            }
        } label: {
            VStack(spacing: 1.5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : Color.accentColor)
                        .frame(height: 9)
                } else {
                    Circle()
                        .fill(isSelected ? Color.white.opacity(0.9) : Color.secondary.opacity(0.45))
                        .frame(width: 3.5, height: 3.5)
                        .frame(height: 9)
                }
                Text(key.shortLabel)
                    .font(.system(size: 7.5, weight: isSelected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .lineLimit(1)
            }
            .frame(width: 26, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor
                            : (isCustomized ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .stroke(
                        isSelected
                            ? Color.accentColor
                            : (isCustomized ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.12)),
                        lineWidth: isSelected ? 1.2 : 0.75
                    )
            )
            .shadow(color: .black.opacity(isSelected ? 0.18 : 0.06), radius: isSelected ? 2 : 0.5, y: 1)
        }
        .buttonStyle(.plain)
        .help("\(key.title) — \(actionSummary(for: key.id))")
    }

    private func staticKeyCap(_ label: String, width: CGFloat = 22) -> some View {
        Text(label)
            .font(.system(size: 7, weight: .medium, design: .rounded))
            .foregroundStyle(.tertiary)
            .frame(width: width, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 0.5)
            )
    }

    private var customizedKeys: [MXKeySpec] {
        mxKeysTopRow.filter { actionMode(for: $0.id) != "native" }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(symbol: "keyboard.fill", color: .gray)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.live.keyboardName)
                            .font(.headline)
                        Text(store.live.keyboardTransport.isEmpty
                             ? "Connect MX Keys via Bluetooth or Bolt"
                             : "\(store.live.keyboardTransport) · HID++ 2.0")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let bat = store.live.keyboardBattery {
                        Label("\(bat)%", systemImage: store.live.keyboardCharging ? "battery.100.bolt" : "battery.75")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(bat <= 20 ? .red : .secondary)
                    }
                }
                .padding(.vertical, 2)
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    // MX Keys S Hardware Top-Down Silhouette
                    VStack(spacing: 5) {
                        HStack(spacing: 2.5) {
                            staticKeyCap("Esc", width: 22)
                            ForEach(mxKeysTopRow.filter { !$0.isNumpad }) { key in
                                keyCap(key)
                            }
                            Spacer().frame(width: 4)
                            HStack(spacing: 2) {
                                staticKeyCap("1", width: 15)
                                staticKeyCap("2", width: 15)
                                staticKeyCap("3", width: 15)
                            }
                            Spacer().frame(width: 4)
                            ForEach(mxKeysTopRow.filter { $0.isNumpad }) { key in
                                keyCap(key)
                            }
                        }

                        // Subtle lower deck silhouette (Main typing + Nav + Numpad)
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.primary.opacity(0.045))
                                .frame(height: 16)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.primary.opacity(0.045))
                                .frame(width: 49, height: 16)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.primary.opacity(0.045))
                                .frame(width: 111, height: 16)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.primary.opacity(0.035))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
                    )

                    // Selected Key Inspector
                    if let sel = mxKeysTopRow.first(where: { $0.id == selectedKeyID }) {
                        let isCustom = actionMode(for: sel.id) != "native"
                        let modeBinding = Binding<String>(
                            get: { actionMode(for: sel.id) },
                            set: { newMode in
                                if newMode == "native" {
                                    store.config.mxKeysRemap.removeValue(forKey: sel.id)
                                } else if newMode == "exec" {
                                    let cur = store.config.mxKeysRemap[sel.id] ?? ""
                                    if !cur.hasPrefix("exec:") {
                                        store.config.mxKeysRemap[sel.id] = "exec:open -a Terminal"
                                    }
                                } else {
                                    store.config.mxKeysRemap[sel.id] = newMode
                                }
                            }
                        )

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(sel.title)
                                        .font(.callout.weight(.semibold))
                                    Text(sel.shortLabel)
                                        .font(.system(size: 10, weight: .medium, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                                    if isCustom {
                                        Text("Customized")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                                    }
                                }
                                Text(sel.isNumpad ? "Numpad top utility row" : "Main function row")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: modeBinding) {
                                Text("Native function").tag("native")
                                Divider()
                                Text("Launchpad").tag("launchpad")
                                Text("Run Shell Command…").tag("exec")
                                Divider()
                                ForEach(ActionCatalog.all.filter { $0.id != "none" && $0.id != "launchpad" }, id: \.id) { item in
                                    Text(item.label).tag(item.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 185)
                        }

                        if actionMode(for: sel.id) == "exec" {
                            let cmdBinding = Binding<String>(
                                get: {
                                    let v = store.config.mxKeysRemap[sel.id] ?? ""
                                    return v.hasPrefix("exec:") ? String(v.dropFirst(5)) : v
                                },
                                set: { store.config.mxKeysRemap[sel.id] = "exec:\($0)" }
                            )
                            HStack(spacing: 6) {
                                Image(systemName: "terminal")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("Shell command (e.g. open -a Terminal)", text: cmdBinding)
                                    .font(.system(.caption, design: .monospaced))
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    // Active Customizations Strip
                    if !customizedKeys.isEmpty {
                        Divider()
                        HStack(spacing: 6) {
                            Text("Active:")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(customizedKeys) { key in
                                Button {
                                    selectedKeyID = key.id
                                } label: {
                                    HStack(spacing: 3) {
                                        if let ic = actionIcon(for: key.id) {
                                            Image(systemName: ic).font(.system(size: 8.5))
                                        }
                                        Text("\(key.shortLabel) → \(actionSummary(for: key.id))")
                                            .font(.caption2)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(Color.accentColor.opacity(0.10), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            } header: {
                HStack {
                    Text("Top-Row Keys (17 Programmable)")
                    Spacer()
                    if !customizedKeys.isEmpty {
                        Text("\(customizedKeys.count) customized")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }

            Section("Backlight") {
                Toggle("Enable Keyboard Backlight", isOn: $store.config.backlight)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Brightness")
                        Spacer()
                        Text("\(store.config.backlightLevel) / 7")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "sun.min")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { Double(store.config.backlightLevel) },
                                set: { store.config.backlightLevel = Int($0.rounded()) }
                            ),
                            in: 0...7
                        )
                        Image(systemName: "sun.max.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!store.config.backlight)
                .opacity(store.config.backlight ? 1.0 : 0.45)
            }

            Section("Function Keys & Layout") {
                Toggle("Use F1–F12 as Standard Function Keys (Fn Lock)", isOn: $store.config.fnLock)
                Picker("Host OS Layout", selection: $store.config.osLayout) {
                    Text("macOS").tag(0)
                    Text("Windows / Linux").tag(1)
                }
                .pickerStyle(.segmented)
            }

            Section("Disable Keys") {
                HStack(spacing: 16) {
                    Toggle("Caps Lock", isOn: disableKeyBinding(0x01))
                    Toggle("Windows / Cmd", isOn: disableKeyBinding(0x02))
                    Toggle("Scroll Lock", isOn: disableKeyBinding(0x04))
                    Toggle("Insert", isOn: disableKeyBinding(0x08))
                }
                .toggleStyle(.checkbox)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 5. Tiling Tab (Interactive Snap Areas Preview + Shortcuts)
struct TilingTabView: View {
    @ObservedObject var store: ConfigStore
    @State private var hoveredZone: SnapZone? = nil

    private enum TileGlyphKind {
        case full, left, right, top, bottom
        case topLeft, topRight, bottomLeft, bottomRight
        case firstThird, center, display, undo
    }

    private struct SnapZone: Equatable {
        let id: String
        let title: String
        let sizeText: String
        let keys: [String]
        let glyph: TileGlyphKind
    }

    private let zoneTopLeft     = SnapZone(id: "tl",  title: "Top-Left Quarter",     sizeText: "50% × 50%",   keys: ["⌃", "⌥", "U"], glyph: .topLeft)
    private let zoneMaximize    = SnapZone(id: "max", title: "Maximize",             sizeText: "100% × 100%", keys: ["⌃", "⌥", "↩"], glyph: .full)
    private let zoneTopRight    = SnapZone(id: "tr",  title: "Top-Right Quarter",    sizeText: "50% × 50%",   keys: ["⌃", "⌥", "I"], glyph: .topRight)
    private let zoneLeft        = SnapZone(id: "l",   title: "Left Half",            sizeText: "50% × 100%",  keys: ["⌃", "⌥", "←"], glyph: .left)
    private let zoneRight       = SnapZone(id: "r",   title: "Right Half",           sizeText: "50% × 100%",  keys: ["⌃", "⌥", "→"], glyph: .right)
    private let zoneBottomLeft  = SnapZone(id: "bl",  title: "Bottom-Left Quarter",  sizeText: "50% × 50%",   keys: ["⌃", "⌥", "J"], glyph: .bottomLeft)
    private let zoneBottom      = SnapZone(id: "bot", title: "Bottom Half",          sizeText: "100% × 50%",  keys: ["⌃", "⌥", "↓"], glyph: .bottom)
    private let zoneBottomRight = SnapZone(id: "br",  title: "Bottom-Right Quarter", sizeText: "50% × 50%",   keys: ["⌃", "⌥", "K"], glyph: .bottomRight)

    private var gapBinding: Binding<Double> {
        Binding(
            get: { Double(min(max(store.config.tilingGap, 0), 40)) },
            set: { store.config.tilingGap = Int(($0 / 2.0).rounded()) * 2 }
        )
    }

    private var gapTextBinding: Binding<String> {
        Binding(
            get: { "\(store.config.tilingGap)" },
            set: { str in
                if let val = Int(str.filter(\.isNumber)) {
                    store.config.tilingGap = min(max(val, 0), 40)
                } else if str.isEmpty {
                    store.config.tilingGap = 0
                }
            }
        )
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Form {
                Section {
                    Toggle(isOn: $store.config.tilingEnabled) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Enable Window Tiling Shortcuts")
                            Text("Snap and resize windows using global keyboard shortcuts (default: on)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: $store.config.tilingSnapAreas) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Enable Drag-to-Edge Snap Areas")
                            Text("Drag any window to a screen edge or corner to snap it (default: on)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Window gap")
                            Text("Space between tiled windows and screen edges")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Slider(value: gapBinding, in: 0...40)
                            .frame(width: 146)
                        HStack(spacing: 4) {
                            TextField("", text: gapTextBinding)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .multilineTextAlignment(.trailing)
                                .font(.callout.monospacedDigit())
                                .frame(width: 38)
                            Text("px")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    sectionHeader("Window Tiling & Snap Areas")
                }

                Section {
                    HStack(alignment: .center, spacing: 16) {
                        snapScreenPreview
                            .frame(width: 244, height: 136)

                        VStack(alignment: .leading, spacing: 6) {
                            if let zone = hoveredZone {
                                HStack(spacing: 6) {
                                    tileGlyph(zone.glyph, active: false, solidAccent: true)
                                        .frame(width: 20, height: 14)
                                    Text(zone.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                                Text("\(zone.title) · \(zone.sizeText) · \(zone.keys.joined())")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 4) {
                                    ForEach(zone.keys, id: \.self) { k in
                                        KeycapBadge(text: k, minWidth: 20)
                                    }
                                }
                            } else {
                                Text("Drag any window to an edge or corner")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("Hover a zone to inspect its resulting size and shortcut. A translucent Apple-blue preview appears before release.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .opacity(store.config.tilingSnapAreas ? 1.0 : 0.4)
                    .disabled(!store.config.tilingSnapAreas)
                } header: {
                    HStack(spacing: 6) {
                        sectionHeader("Snap Zones Preview")
                        if !store.config.tilingSnapAreas {
                            Text("Disabled")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Section {
                    Group {
                        shortcutGroupHeader("Window")
                        shortcutRow(glyph: .full, title: "Maximize", groups: [["⌃", "⌥", "↩"]])
                        shortcutRow(glyph: .center, title: "Center / Restore", groups: [["⌃", "⌥", "C"], ["⌃", "⌥", "⌫"]])

                        shortcutGroupHeader("Halves")
                        shortcutRow(glyph: .left, title: "Left / Right Half", groups: [["⌃", "⌥", "←"], ["⌃", "⌥", "→"]])
                        shortcutRow(glyph: .top, title: "Top / Bottom Half", groups: [["⌃", "⌥", "↑"], ["⌃", "⌥", "↓"]])

                        shortcutGroupHeader("Quarters")
                        shortcutRow(glyph: .topLeft, title: "Top-Left / Top-Right", groups: [["⌃", "⌥", "U"], ["⌃", "⌥", "I"]])
                        shortcutRow(glyph: .bottomLeft, title: "Bottom-Left / Bottom-Right", groups: [["⌃", "⌥", "J"], ["⌃", "⌥", "K"]])

                        shortcutGroupHeader("Thirds & Display")
                        shortcutRow(glyph: .firstThird, title: "First Third", groups: [["⌃", "⌥", "D"]])
                        shortcutRow(glyph: .display, title: "Next / Prev Display", groups: [["⌃", "⌥", "⌘", "→"], ["⌃", "⌥", "⌘", "←"]])
                    }
                    .opacity(store.config.tilingEnabled ? 1.0 : 0.4)
                    .disabled(!store.config.tilingEnabled)
                } header: {
                    HStack(spacing: 6) {
                        sectionHeader("Default Shortcuts")
                        if !store.config.tilingEnabled {
                            Text("Disabled")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button("Customize…") {
                            NSWorkspace.shared.open(store.configURL)
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        .help("Edit custom tiling shortcuts in ~/.config/logid-c/config.ini")
                    }
                }
            }
            .formStyle(.grouped)

            // Subtle bottom fade hinting at scrollable shortcuts below
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor).opacity(0), Color(nsColor: .windowBackgroundColor).opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 12)
            .allowsHitTesting(false)
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func shortcutGroupHeader(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 2)
    }

    private var snapScreenPreview: some View {
        let rawGap = CGFloat(min(max(store.config.tilingGap, 0), 40))
        let spacing = 3.5 + rawGap * 0.16
        let inset = 6.0 + rawGap * 0.20

        return GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let innerW = max(1, w - inset * 2)
            let innerH = max(1, h - inset * 2)
            let cornerW = max(24, innerW * 0.19)
            let cornerH = max(22, innerH * 0.24)

            ZStack {
                // High-contrast miniature display frame
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.primary.opacity(0.22), lineWidth: 1.25)
                    )

                VStack(spacing: spacing) {
                    // Top row: TL corner | Maximize strip | TR corner
                    HStack(spacing: spacing) {
                        snapZoneCell(zoneTopLeft)
                            .frame(width: cornerW)
                        snapZoneCell(zoneMaximize)
                            .frame(maxWidth: .infinity)
                        snapZoneCell(zoneTopRight)
                            .frame(width: cornerW)
                    }
                    .frame(height: cornerH)

                    // Middle row: Left strip | No-snap center | Right strip
                    HStack(spacing: spacing) {
                        snapZoneCell(zoneLeft)
                            .frame(width: cornerW)

                        ZStack {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(
                                    Color.secondary.opacity(0.32),
                                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                                )
                            Text("No snap")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        snapZoneCell(zoneRight)
                            .frame(width: cornerW)
                    }
                    .frame(maxHeight: .infinity)

                    // Bottom row: BL corner | Bottom strip | BR corner
                    HStack(spacing: spacing) {
                        snapZoneCell(zoneBottomLeft)
                            .frame(width: cornerW)
                        snapZoneCell(zoneBottom)
                            .frame(maxWidth: .infinity)
                        snapZoneCell(zoneBottomRight)
                            .frame(width: cornerW)
                    }
                    .frame(height: cornerH)
                }
                .padding(inset)
                .animation(.easeOut(duration: 0.14), value: store.config.tilingGap)
            }
        }
    }

    private func snapZoneCell(_ zone: SnapZone) -> some View {
        let isHot = hoveredZone == zone
        return tileGlyph(zone.glyph, active: isHot, solidAccent: true)
            .frame(width: 20, height: 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isHot ? Color.accentColor : Color.accentColor.opacity(0.16))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(isHot ? Color.accentColor : Color.accentColor.opacity(0.45), lineWidth: 0.9)
            )
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.1)) {
                    hoveredZone = hovering ? zone : (hoveredZone == zone ? nil : hoveredZone)
                }
            }
    }

    private func tileGlyph(_ kind: TileGlyphKind, active: Bool, solidAccent: Bool = false) -> some View {
        let strokeColor: Color = active ? .white.opacity(0.95) : (solidAccent ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.75))
        let fillColor: Color = active ? .white : Color.accentColor
        let bgColor: Color = active ? .white.opacity(0.15) : Color.accentColor.opacity(0.08)

        return GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(bgColor)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .stroke(strokeColor, lineWidth: 1.1)
                switch kind {
                case .full:
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(fillColor)
                        .padding(2)
                case .left:
                    Rectangle().fill(fillColor).frame(width: w * 0.5).padding(1.5)
                case .right:
                    Rectangle().fill(fillColor).frame(width: w * 0.5).offset(x: w * 0.5).padding(1.5)
                case .top:
                    Rectangle().fill(fillColor).frame(height: h * 0.5).padding(1.5)
                case .bottom:
                    Rectangle().fill(fillColor).frame(height: h * 0.5).offset(y: h * 0.5).padding(1.5)
                case .topLeft:
                    Rectangle().fill(fillColor).frame(width: w * 0.5, height: h * 0.5).padding(1.5)
                case .topRight:
                    Rectangle().fill(fillColor).frame(width: w * 0.5, height: h * 0.5).offset(x: w * 0.5).padding(1.5)
                case .bottomLeft:
                    Rectangle().fill(fillColor).frame(width: w * 0.5, height: h * 0.5).offset(y: h * 0.5).padding(1.5)
                case .bottomRight:
                    Rectangle().fill(fillColor).frame(width: w * 0.5, height: h * 0.5).offset(x: w * 0.5, y: h * 0.5).padding(1.5)
                case .firstThird:
                    Rectangle().fill(fillColor).frame(width: w * 0.36).padding(1.5)
                case .center:
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(fillColor)
                        .frame(width: w * 0.55, height: h * 0.55)
                        .offset(x: w * 0.225, y: h * 0.225)
                case .display:
                    HStack(spacing: 1.5) {
                        Rectangle().fill(strokeColor.opacity(0.35))
                        Rectangle().fill(fillColor)
                    }.padding(2)
                case .undo:
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .stroke(fillColor, style: StrokeStyle(lineWidth: 1, dash: [2, 1]))
                        .padding(2)
                }
            }
        }
    }

    private func shortcutRow(glyph: TileGlyphKind, title: String, groups: [[String]]) -> some View {
        HStack(spacing: 10) {
            tileGlyph(glyph, active: false, solidAccent: true)
                .frame(width: 18, height: 13)
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
            Spacer()
            HStack(spacing: 6) {
                ForEach(Array(groups.enumerated()), id: \.offset) { idx, keys in
                    if idx > 0 {
                        Text("/")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    HStack(spacing: 4) {
                        ForEach(keys, id: \.self) { key in
                            KeycapBadge(text: key, minWidth: 20)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 6. Trackpad Tab
struct TrackpadTabView: View {
    @ObservedObject var store: ConfigStore

    private func binding(for key: String) -> Binding<String> {
        Binding(
            get: { store.config.trackpadGestures[key] ?? "none" },
            set: { store.config.trackpadGestures[key] = $0 }
        )
    }

    var body: some View {
        Form {
            Section("Multitouch Engine") {
                Toggle("Enable Trackpad Multitouch Gestures", isOn: $store.config.trackpadEnabled)
            }

            Section("Three & Four Finger Clicks / Taps") {
                ActionPicker(title: "Three-Finger Click", selection: binding(for: "click_3"))
                ActionPicker(title: "Three-Finger Tap", selection: binding(for: "tap_3"))
                ActionPicker(title: "Four-Finger Click", selection: binding(for: "click_4"))
                ActionPicker(title: "Four-Finger Tap", selection: binding(for: "tap_4"))
            }

            Section("Swipes & TipTaps") {
                ActionPicker(title: "Three-Finger Swipe Up", selection: binding(for: "swipe_3_up"))
                ActionPicker(title: "Three-Finger Swipe Down", selection: binding(for: "swipe_3_down"))
                ActionPicker(title: "Four-Finger Swipe Left", selection: binding(for: "swipe_4_left"))
                ActionPicker(title: "Four-Finger Swipe Right", selection: binding(for: "swipe_4_right"))
                ActionPicker(title: "Rest 1 + Tap Left", selection: binding(for: "rest_1_tap_1_left"))
                ActionPicker(title: "Rest 1 + Tap Right", selection: binding(for: "rest_1_tap_1_right"))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 7. BSP Auto-Tiling & Daemon Tab (Dynamic Layout Preview)
struct BSPTabView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section("Automatic Tiling (yabai + skhd Style)") {
                Toggle("Enable Automatic BSP / Stack Tiling", isOn: $store.config.bspEnabled)

                HStack(spacing: 16) {
                    layoutPreview
                        .frame(width: 120, height: 74)

                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Layout", selection: $store.config.bspLayout) {
                            Text("BSP").tag("bsp")
                            Text("Stack").tag("stack")
                            Text("Float").tag("float")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        Picker("Focus Follows Mouse", selection: $store.config.bspFFM) {
                            Text("Off").tag("off")
                            Text("Autofocus").tag("autofocus")
                            Text("Autoraise").tag("autoraise")
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Section("Geometry & Padding") {
                Stepper("Inner Window Gap: \(store.config.bspGap) px",
                        value: $store.config.bspGap, in: 0...64, step: 2)
                HStack {
                    Text("Default Split Ratio")
                    Spacer()
                    Slider(value: $store.config.bspSplitRatio, in: 0.15...0.85, step: 0.05)
                        .frame(width: 210)
                    Text(String(format: "%.2f", store.config.bspSplitRatio))
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
                HStack(spacing: 16) {
                    Stepper("Top: \(store.config.bspTopPad)", value: $store.config.bspTopPad, in: 0...64, step: 2)
                    Stepper("Bottom: \(store.config.bspBottomPad)", value: $store.config.bspBottomPad, in: 0...64, step: 2)
                }
                HStack(spacing: 16) {
                    Stepper("Left: \(store.config.bspLeftPad)", value: $store.config.bspLeftPad, in: 0...64, step: 2)
                    Stepper("Right: \(store.config.bspRightPad)", value: $store.config.bspRightPad, in: 0...64, step: 2)
                }
                TextField("Auto-Float Apps", text: $store.config.bspFloatApps)
            }

            Section("Menu Bar & Hotkeys") {
                Toggle("Show Battery & BSP Layout in macOS Menu Bar", isOn: $store.config.menubarEnabled)
                HStack {
                    Text("Focus / Swap")
                    Spacer()
                    KeycapBadge(text: "⌥ H J K L")
                    KeycapBadge(text: "⌥⇧ H J K L")
                }
                HStack {
                    Text("Rotate / Float / Layout")
                    Spacer()
                    KeycapBadge(text: "⌥R")
                    KeycapBadge(text: "⌥T")
                    KeycapBadge(text: "⌥M")
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var layoutPreview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                )

            if store.config.bspLayout == "bsp" {
                HStack(spacing: 3) {
                    tileRect(0.28)
                    VStack(spacing: 3) {
                        tileRect(0.20)
                        tileRect(0.14)
                    }
                }
                .padding(5)
            } else if store.config.bspLayout == "stack" {
                ZStack {
                    tileRect(0.12).offset(x: -4, y: -4)
                    tileRect(0.20)
                    tileRect(0.30).offset(x: 4, y: 4)
                }
                .padding(10)
            } else {
                ZStack {
                    tileRect(0.18).frame(width: 56, height: 36).offset(x: -16, y: -8)
                    tileRect(0.28).frame(width: 56, height: 36).offset(x: 16, y: 8)
                }
            }
        }
    }

    private func tileRect(_ opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(Color.accentColor.opacity(opacity))
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(Color.accentColor.opacity(0.45), lineWidth: 0.75)
            )
    }
}

// MARK: - 8. Daemon Tab
struct DaemonTabView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(
                        symbol: "gearshape.2.fill",
                        color: store.live.daemonRunning ? .green : .secondary
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.live.daemonRunning ? "Background Daemon Active" : "Background Daemon Stopped")
                            .font(.headline)
                        Text(store.live.daemonBinaryPath ?? "Binary not found — build with `make` first")
                            .font(.caption.monospaced())
                            .foregroundStyle(store.live.daemonBinaryPath == nil ? .red : .secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if store.live.daemonRunning {
                        Button("Stop") { store.stopDaemon() }
                        Button("Restart") { store.restartDaemon() }
                    } else {
                        Button("Start") { store.startDaemon() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 2)
            }

            Section("Launch at Login") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("macOS LaunchAgent")
                        Text(store.live.daemonInstalled
                             ? "Installed at ~/Library/LaunchAgents/com.logid-c.agent.plist"
                             : "Not installed — daemon will not start automatically at login")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if store.live.daemonInstalled {
                        Button("Uninstall Daemon", role: .destructive) {
                            store.uninstallDaemon()
                        }
                        .foregroundStyle(.red)
                    } else {
                        Button("Install LaunchAgent") {
                            store.installDaemon()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Toggle("Show Menu Bar Icon", isOn: $store.config.menubarEnabled)
            }

            Section("macOS Permissions") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility")
                        Text("Required for window tiling, drag-to-edge snap areas, and global hotkeys")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Grant Access…") {
                        store.requestPermissions(
                            openPane: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                        )
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Input Monitoring")
                        Text("Required for Logitech HID++ mouse & keyboard control")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Grant Access…") {
                        store.requestPermissions(
                            openPane: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
                        )
                    }
                }
            }

            Section("Diagnostics") {
                HStack {
                    Text("Daemon Log (~/Library/Logs/logid-c.log)")
                    Spacer()
                    Button("Open Log") {
                        if FileManager.default.fileExists(atPath: store.logURL.path) {
                            NSWorkspace.shared.open(store.logURL)
                        } else {
                            store.statusMessage = "No log file yet"
                        }
                    }
                    Button("Open Errors") {
                        if FileManager.default.fileExists(atPath: store.errLogURL.path) {
                            NSWorkspace.shared.open(store.errLogURL)
                        } else {
                            store.statusMessage = "No error log yet"
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { store.refreshDaemonStatus() }
    }
}
