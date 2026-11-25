import SwiftUI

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
                DeviceHeaderCard(
                    symbol: "computermouse.fill",
                    tint: .blue,
                    name: store.live.name,
                    transport: store.live.transport,
                    connected: isConnected,
                    battery: store.live.battery,
                    charging: store.live.charging,
                    checking: store.isProbingDevices
                )
            }
            .onAppear {
                store.refreshLive()
            }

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

