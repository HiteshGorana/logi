import SwiftUI

enum GestureDirection: String, CaseIterable, Identifiable {
    case up, down, left, right
    var id: String { rawValue }

    var label: String {
        switch self {
        case .up:    return "Swipe Up"
        case .down:  return "Swipe Down"
        case .left:  return "Swipe Left"
        case .right: return "Swipe Right"
        }
    }

    var arrowSymbol: String {
        switch self {
        case .up:    return "arrow.up"
        case .down:  return "arrow.down"
        case .left:  return "arrow.left"
        case .right: return "arrow.right"
        }
    }

    var hint: String? {
        switch self {
        case .left, .right: return "Natural direction"
        case .up, .down:    return nil
        }
    }
}

enum GestureTarget: Equatable {
    case direction(GestureDirection)
    case click
}

enum ThumbPadGeometry {
    static let padSize: CGFloat = 128
    static let padCornerRadius: CGFloat = 20
    static let pillWidth: CGFloat = 172
    static let horizontalGap: CGFloat = 24
    static let verticalGap: CGFloat = 20
    static let edgeBandThickness: CGFloat = 26
    static let centerDotDiameter: CGFloat = 22

    static func padRect(in containerSize: CGSize) -> CGRect {
        let cx = containerSize.width / 2
        let cy = containerSize.height / 2
        return CGRect(
            x: cx - padSize / 2,
            y: cy - padSize / 2,
            width: padSize,
            height: padSize
        )
    }

    /// Cross connector arm from pad center to the inner edge of each dropdown.
    static func connectorSegment(for dir: GestureDirection, in containerSize: CGSize) -> (start: CGPoint, end: CGPoint) {
        let pad = padRect(in: containerSize)
        let center = CGPoint(x: pad.midX, y: pad.midY)
        switch dir {
        case .up:
            return (center, CGPoint(x: pad.midX, y: pad.minY - verticalGap))
        case .down:
            return (center, CGPoint(x: pad.midX, y: pad.maxY + verticalGap))
        case .left:
            return (center, CGPoint(x: pad.minX - horizontalGap, y: pad.midY))
        case .right:
            return (center, CGPoint(x: pad.maxX + horizontalGap, y: pad.midY))
        }
    }

    /// Edge hit zone rect in pad-local coordinates (0...padSize).
    static func edgeHitZone(for dir: GestureDirection) -> CGRect {
        let inset: CGFloat = 22
        let t = edgeBandThickness
        switch dir {
        case .up:
            return CGRect(x: inset, y: 0, width: padSize - inset * 2, height: t)
        case .down:
            return CGRect(x: inset, y: padSize - t, width: padSize - inset * 2, height: t)
        case .left:
            return CGRect(x: 0, y: inset, width: t, height: padSize - inset * 2)
        case .right:
            return CGRect(x: padSize - t, y: inset, width: t, height: padSize - inset * 2)
        }
    }

    /// Maps threshold (10...200 px) to a visual ring radius inside the pad.
    static func thresholdRadius(for thresholdPx: Double) -> CGFloat {
        let clamped = min(max(thresholdPx, 10), 200)
        let norm = (clamped - 10) / 190.0
        return CGFloat(18.0 + norm * 34.0)
    }

    static func runSelfTest() -> Bool {
        let size = CGSize(width: 560, height: 280)
        let pad = padRect(in: size)
        let localBounds = CGRect(origin: .zero, size: CGSize(width: padSize, height: padSize))
        for dir in GestureDirection.allCases {
            let zone = edgeHitZone(for: dir)
            guard localBounds.contains(zone), zone.width > 0, zone.height > 0 else {
                fputs("FAIL: invalid edge hit zone for \(dir.rawValue)\n", stderr)
                return false
            }
            let seg = connectorSegment(for: dir, in: size)
            guard hypot(seg.start.x - pad.midX, seg.start.y - pad.midY) < 0.01 else {
                fputs("FAIL: connector for \(dir.rawValue) does not start at pad center\n", stderr)
                return false
            }
            let dist = hypot(seg.end.x - seg.start.x, seg.end.y - seg.start.y)
            guard dist > padSize / 2 else {
                fputs("FAIL: connector for \(dir.rawValue) does not extend outside pad\n", stderr)
                return false
            }
        }
        return true
    }
}

struct GesturesTabView: View {
    @ObservedObject var store: ConfigStore
    @State private var hoveredTarget: GestureTarget? = nil
    @State private var dragOffset: CGSize = .zero
    @State private var isDraggingPad: Bool = false
    @State private var thresholdText: String = ""

    private static let defaultClick = "space_next_loop"
    private static let defaultThreshold: Double = 50

    private var sensitivityChanged: Bool {
        store.config.gestureClick != Self.defaultClick ||
        Int(store.config.gestureThreshold) != Int(Self.defaultThreshold)
    }

    private func isAssigned(_ id: String) -> Bool {
        !id.isEmpty && id != "none"
    }

    private func actionLabel(for id: String) -> String {
        ActionCatalog.all.first(where: { $0.id == id })?.label ?? id
    }

    private func actionSymbol(for id: String) -> String {
        switch id {
        case "none": return "minus.circle"
        case "mission_control": return "squares.leading.rectangle"
        case "app_expose": return "rectangle.3.group"
        case "show_desktop": return "menubar.dock.rectangle"
        case "launchpad": return "square.grid.3x3"
        case "space_left": return "arrow.left.to.line"
        case "space_right": return "arrow.right.to.line"
        case "space_next_loop": return "arrow.triangle.2.circlepath"
        case "browser_back": return "chevron.backward"
        case "browser_forward": return "chevron.forward"
        case "middle_click": return "computermouse"
        case "smartshift_toggle": return "dial.medium"
        case "play_pause": return "playpause"
        case "next_track": return "forward.end"
        case "prev_track": return "backward.end"
        case "vol_up": return "speaker.wave.3"
        case "vol_down": return "speaker.wave.1"
        case "mute": return "speaker.slash"
        default: return "bolt.fill"
        }
    }

    private func binding(for dir: GestureDirection) -> Binding<String> {
        switch dir {
        case .up:    return $store.config.gestureUp
        case .down:  return $store.config.gestureDown
        case .left:  return $store.config.gestureLeft
        case .right: return $store.config.gestureRight
        }
    }

    private func value(for dir: GestureDirection) -> String {
        switch dir {
        case .up:    return store.config.gestureUp
        case .down:  return store.config.gestureDown
        case .left:  return store.config.gestureLeft
        case .right: return store.config.gestureRight
        }
    }

    private var activeDragDirection: GestureDirection? {
        let radius = ThumbPadGeometry.thresholdRadius(for: store.config.gestureThreshold)
        let dist = hypot(dragOffset.width, dragOffset.height)
        guard isDraggingPad, dist >= radius else { return nil }
        if abs(dragOffset.width) >= abs(dragOffset.height) {
            return dragOffset.width < 0 ? .left : .right
        } else {
            return dragOffset.height < 0 ? .up : .down
        }
    }

    private func isHighlighted(_ dir: GestureDirection) -> Bool {
        hoveredTarget == .direction(dir) || activeDragDirection == dir
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    ZStack {
                        // 1. Faint cross behind the pad, arms ending at each dropdown
                        GeometryReader { geo in
                            Canvas { ctx, _ in
                                for dir in GestureDirection.allCases {
                                    let seg = ThumbPadGeometry.connectorSegment(for: dir, in: geo.size)
                                    let hot = isHighlighted(dir)
                                    let assigned = isAssigned(value(for: dir))
                                    var path = Path()
                                    path.move(to: seg.start)
                                    path.addLine(to: seg.end)
                                    let color = hot
                                        ? Color.accentColor.opacity(0.65)
                                        : Color.primary.opacity(assigned ? 0.14 : 0.08)
                                    ctx.stroke(path, with: .color(color), lineWidth: hot ? 1.5 : 1.0)
                                }
                            }
                        }
                        .allowsHitTesting(false)

                        // 2. Spatial layout: Up / (Left — Pad — Right) / Down
                        VStack(spacing: ThumbPadGeometry.verticalGap) {
                            directionControl(.up, alignment: .center)

                            HStack(spacing: ThumbPadGeometry.horizontalGap) {
                                directionControl(.left, alignment: .trailing)
                                thumbPadView
                                directionControl(.right, alignment: .leading)
                            }

                            directionControl(.down, alignment: .center)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 276)

                    Text("Thumb Pad · hold gesture button and swipe")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } header: {
                Text("THUMB GESTURE PAD")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Section {
                // Short Click Action
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Short Click Action")
                            .font(.body)
                        Text("Triggered on a quick press without swiping")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    gesturePillMenu(
                        value: store.config.gestureClick,
                        selection: $store.config.gestureClick,
                        isHot: hoveredTarget == .click,
                        width: 195
                    )
                }
                .onHover { hovering in
                    hoveredTarget = hovering ? .click : (hoveredTarget == .click ? nil : hoveredTarget)
                }

                // Swipe Threshold
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Swipe Threshold")
                            .font(.body)
                        Text("Distance the thumb must travel to trigger a swipe (default 50 px)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { store.config.gestureThreshold },
                                set: {
                                    let rounded = ($0 / 5.0).rounded() * 5.0
                                    store.config.gestureThreshold = min(max(rounded, 10), 200)
                                    thresholdText = "\(Int(store.config.gestureThreshold))"
                                }
                            ),
                            in: 10...200
                        )
                        .frame(width: 150)

                        HStack(spacing: 3) {
                            TextField("", text: $thresholdText)
                                .textFieldStyle(.roundedBorder)
                                .font(.callout.monospacedDigit())
                                .multilineTextAlignment(.trailing)
                                .frame(width: 48)
                                .onSubmit { commitThresholdText() }
                                .onChange(of: thresholdText) { newVal in
                                    if let num = Double(newVal), num >= 10, num <= 200 {
                                        store.config.gestureThreshold = num.rounded()
                                    }
                                }
                            Text("px")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("CLICK & SENSITIVITY")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if sensitivityChanged {
                        Button("Reset") {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                store.config.gestureClick = Self.defaultClick
                                store.config.gestureThreshold = Self.defaultThreshold
                                thresholdText = "\(Int(Self.defaultThreshold))"
                            }
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            thresholdText = "\(Int(store.config.gestureThreshold))"
        }
        .onChange(of: store.config.gestureThreshold) { newVal in
            let s = "\(Int(newVal))"
            if thresholdText != s { thresholdText = s }
        }
    }

    private func commitThresholdText() {
        if let num = Double(thresholdText) {
            let clamped = min(max(num.rounded(), 10), 200)
            store.config.gestureThreshold = clamped
            thresholdText = "\(Int(clamped))"
        } else {
            thresholdText = "\(Int(store.config.gestureThreshold))"
        }
    }

    private var thumbPadView: some View {
        let size = ThumbPadGeometry.padSize
        let radius = ThumbPadGeometry.thresholdRadius(for: store.config.gestureThreshold)
        let clickHot = hoveredTarget == .click
        let clickAssigned = isAssigned(store.config.gestureClick)

        return ZStack {
            // Pad base
            RoundedRectangle(cornerRadius: ThumbPadGeometry.padCornerRadius, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: ThumbPadGeometry.padCornerRadius, style: .continuous)
                        .stroke(Color.primary.opacity(0.20), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.06), radius: 4, y: 1)

            // Threshold ring inside the pad (scales live with swipe threshold)
            Circle()
                .stroke(
                    isDraggingPad && activeDragDirection != nil
                        ? Color.accentColor.opacity(0.75)
                        : Color.accentColor.opacity(0.28),
                    style: StrokeStyle(lineWidth: 1.25, dash: [3, 3])
                )
                .frame(width: radius * 2, height: radius * 2)
                .animation(.easeOut(duration: 0.12), value: radius)

            // 4 edge hit zones
            ForEach(GestureDirection.allCases) { dir in
                let zone = ThumbPadGeometry.edgeHitZone(for: dir)
                let hot = isHighlighted(dir)
                let assigned = isAssigned(value(for: dir))
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hot ? Color.accentColor.opacity(0.22) : Color.clear)
                    Image(systemName: dir.arrowSymbol)
                        .font(.system(size: 10, weight: hot ? .bold : .semibold))
                        .foregroundStyle(
                            hot
                                ? Color.accentColor
                                : (assigned ? Color.secondary.opacity(0.75) : Color.secondary.opacity(0.32))
                        )
                }
                .frame(width: zone.width, height: zone.height)
                .contentShape(Rectangle())
                .position(x: zone.midX, y: zone.midY)
                .onHover { hovering in
                    hoveredTarget = hovering ? .direction(dir) : (hoveredTarget == .direction(dir) ? nil : hoveredTarget)
                }
            }

            // Center "Click" dot (mapped to Short Click Action) + live swipe dot when dragging
            ZStack {
                Circle()
                    .fill(
                        clickHot
                            ? Color.accentColor
                            : (clickAssigned ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.45))
                    )
                    .frame(
                        width: isDraggingPad ? 12 : (clickHot ? 14 : 11),
                        height: isDraggingPad ? 12 : (clickHot ? 14 : 11)
                    )
                    .overlay(
                        Circle()
                            .stroke(Color.accentColor.opacity(clickHot ? 0.35 : 0), lineWidth: 5)
                    )
                    .offset(dragOffset)
            }
            .frame(width: ThumbPadGeometry.centerDotDiameter, height: ThumbPadGeometry.centerDotDiameter)
            .contentShape(Circle())
            .help("Click · \(actionLabel(for: store.config.gestureClick))")
            .onHover { hovering in
                hoveredTarget = hovering ? .click : (hoveredTarget == .click ? nil : hoveredTarget)
            }
        }
        .frame(width: size, height: size)
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { val in
                    isDraggingPad = true
                    let maxR = size / 2 - 12
                    let dx = val.translation.width
                    let dy = val.translation.height
                    let d = hypot(dx, dy)
                    if d > maxR {
                        dragOffset = CGSize(width: dx / d * maxR, height: dy / d * maxR)
                    } else {
                        dragOffset = val.translation
                    }
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                        dragOffset = .zero
                        isDraggingPad = false
                    }
                }
        )
    }

    private func directionControl(_ dir: GestureDirection, alignment: HorizontalAlignment) -> some View {
        let hot = isHighlighted(dir)
        return VStack(alignment: alignment, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: dir.arrowSymbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(dir.label)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(hot ? Color.accentColor : Color.secondary)

            gesturePillMenu(
                value: value(for: dir),
                selection: binding(for: dir),
                isHot: hot,
                width: ThumbPadGeometry.pillWidth
            )

            if let hint = dir.hint {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(.secondary.opacity(0.8))
            }
        }
        .onHover { hovering in
            hoveredTarget = hovering ? .direction(dir) : (hoveredTarget == .direction(dir) ? nil : hoveredTarget)
        }
    }

    private func gesturePillMenu(
        value: String,
        selection: Binding<String>,
        isHot: Bool,
        width: CGFloat
    ) -> some View {
        let assigned = isAssigned(value)
        return HStack(spacing: 4) {
            Image(systemName: actionSymbol(for: value))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(assigned ? Color.accentColor : .secondary)
                .frame(width: 22, alignment: .center)
            Text(actionLabel(for: value))
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(assigned ? .primary : .secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary.opacity(isHot ? 0.95 : 0.55))
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHot ? Color.accentColor.opacity(0.09) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(
                    isHot ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.16),
                    lineWidth: isHot ? 1.15 : 0.8
                )
        )
        .overlay {
            Menu {
                ForEach(ActionCatalog.all, id: \.id) { opt in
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
}

