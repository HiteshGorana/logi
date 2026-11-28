import AppKit
import SwiftUI

private struct RadialDiagramWedge: Shape {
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

struct RadialTabView: View {
    @ObservedObject var store: ConfigStore
    @State private var hoveredIndex: Int? = nil
    @State private var selectedIndex: Int = 0

    private let ringSize: CGFloat = 176
    private let outerR: CGFloat = 84
    private let innerR: CGFloat = 30
    private let columnWidth: CGFloat = 188
    private let pillHeight: CGFloat = 32
    private let pillGap: CGFloat = 10

    private var slices: [RadialSlice] { store.config.radialSlices }

    private var activeIndex: Int? {
        if let h = hoveredIndex, slices.indices.contains(h) { return h }
        return slices.indices.contains(selectedIndex) ? selectedIndex : nil
    }

    private func isHighlighted(_ idx: Int) -> Bool {
        hoveredIndex == idx || selectedIndex == idx
    }

    private var rightIndices: [Int] {
        let n = slices.count
        let rightCount = (n + 1) / 2
        return Array(0..<rightCount)
    }

    private var leftIndices: [Int] {
        let n = slices.count
        let rightCount = (n + 1) / 2
        return Array((rightCount..<n).reversed())
    }

    private var currentMouseTrigger: String {
        if store.config.btnModeShift == "radial_menu" { return "mode_shift" }
        if store.config.btnMiddle == "radial_menu"    { return "middle" }
        if store.config.btnBack == "radial_menu"      { return "back" }
        if store.config.btnForward == "radial_menu"   { return "forward" }
        if store.config.gestureClick == "radial_menu" { return "gesture_click" }
        return "none"
    }

    private func setMouseTrigger(_ key: String) {
        if store.config.btnModeShift == "radial_menu" { store.config.btnModeShift = "none" }
        if store.config.btnMiddle == "radial_menu"    { store.config.btnMiddle = "none" }
        if store.config.btnBack == "radial_menu"      { store.config.btnBack = "none" }
        if store.config.btnForward == "radial_menu"   { store.config.btnForward = "none" }
        if store.config.gestureClick == "radial_menu" { store.config.gestureClick = "none" }
        switch key {
        case "mode_shift":    store.config.btnModeShift = "radial_menu"
        case "middle":        store.config.btnMiddle = "radial_menu"
        case "back":          store.config.btnBack = "radial_menu"
        case "forward":       store.config.btnForward = "radial_menu"
        case "gesture_click": store.config.gestureClick = "radial_menu"
        default: break
        }
    }

    var body: some View {
        Form {
            // MARK: Hero Interactive Actions Ring Diagram
            Section {
                VStack(spacing: 10) {
                    ZStack {
                        // 1. Crisp leader lines from pill inner edges to slice outer edges
                        GeometryReader { geo in
                            Canvas { ctx, _ in
                                let cx = geo.size.width * 0.5
                                let cy = geo.size.height * 0.5
                                let count = max(1, slices.count)
                                let step = 360.0 / Double(count)
                                let targetR = outerR

                                for idx in 0..<count {
                                    let deg = -90.0 + Double(idx) * step
                                    let rad = deg * .pi / 180.0
                                    let end = CGPoint(
                                        x: cx + cos(rad) * targetR,
                                        y: cy + sin(rad) * targetR
                                    )
                                    let hot = isHighlighted(idx)
                                    let start: CGPoint
                                    if let rPos = rightIndices.firstIndex(of: idx) {
                                        let y = rowY(position: rPos, total: rightIndices.count, height: geo.size.height)
                                        start = CGPoint(x: geo.size.width - columnWidth - 4, y: y)
                                    } else if let lPos = leftIndices.firstIndex(of: idx) {
                                        let y = rowY(position: lPos, total: leftIndices.count, height: geo.size.height)
                                        start = CGPoint(x: columnWidth + 4, y: y)
                                    } else {
                                        continue
                                    }

                                    var path = Path()
                                    path.move(to: start)
                                    let bendX = start.x + (end.x - start.x) * 0.42
                                    path.addLine(to: CGPoint(x: bendX, y: start.y))
                                    path.addLine(to: end)

                                    let color = hot
                                        ? Color.accentColor.opacity(0.80)
                                        : Color.primary.opacity(0.14)
                                    ctx.stroke(path, with: .color(color), lineWidth: hot ? 1.5 : 1.0)
                                }
                            }
                        }
                        .allowsHitTesting(false)

                        // 2. Left pills — Interactive Ring — Right pills
                        HStack(spacing: 0) {
                            VStack(spacing: pillGap) {
                                ForEach(leftIndices, id: \.self) { idx in
                                    slicePillControl(idx: idx)
                                }
                            }
                            .frame(width: columnWidth)

                            Spacer(minLength: 12)

                            interactiveRingView

                            Spacer(minLength: 12)

                            VStack(spacing: pillGap) {
                                ForEach(rightIndices, id: \.self) { idx in
                                    slicePillControl(idx: idx)
                                }
                            }
                            .frame(width: columnWidth)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 228, maxHeight: 228)

                    HStack(spacing: 10) {
                        Text("Actions Ring · click any pill or slice to assign action")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Spacer()

                        if slices.count < 8 {
                            Button {
                                store.config.radialSlices.append(RadialSlice(label: "New", action: "mission_control"))
                                selectedIndex = store.config.radialSlices.count - 1
                            } label: {
                                Label("Add Slice", systemImage: "plus")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        if slices.count > 2, slices.indices.contains(selectedIndex) {
                            Button {
                                store.config.radialSlices.remove(at: selectedIndex)
                                selectedIndex = min(selectedIndex, store.config.radialSlices.count - 1)
                            } label: {
                                Label("Remove", systemImage: "minus")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Button("Test Ring") {
                            launchRadialPreview()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                HStack {
                    Text("ACTIONS RING (\(slices.count) OF 8 SLICES)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if slices != RadialSlice.defaults {
                        Button("Reset Defaults") {
                            store.config.radialSlices = RadialSlice.defaults
                            selectedIndex = 0
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                    }
                }
            }

            // MARK: Trigger & Customization
            Section {
                Toggle(isOn: $store.config.radialEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Radial Menu")
                            .font(.body)
                        Text("On-demand circular actions ring at cursor (0 MB RAM while idle)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Global Hotkey")
                            .font(.body)
                        Text("Keyboard shortcut to open the ring at cursor (e.g. opt+space)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("", text: $store.config.radialShortcut, prompt: Text("opt+space"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .font(.callout.monospaced())
                        .multilineTextAlignment(.trailing)
                        .frame(width: 140)
                }

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MX Mouse Button")
                            .font(.body)
                        Text("Bind any MX Master button directly to open the Actions Ring")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { currentMouseTrigger },
                        set: { setMouseTrigger($0) }
                    )) {
                        Text("None").tag("none")
                        Text("Mode Shift (Top)").tag("mode_shift")
                        Text("Middle Click").tag("middle")
                        Text("Back Button").tag("back")
                        Text("Forward Button").tag("forward")
                        Text("Thumb Gesture Click").tag("gesture_click")
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                if slices.indices.contains(selectedIndex) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Slice \(selectedIndex + 1) Label")
                                .font(.body)
                            Text("Short label shown inside slice \(selectedIndex + 1) on the ring")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("", text: Binding(
                            get: { store.config.radialSlices[selectedIndex].label },
                            set: { store.config.radialSlices[selectedIndex].label = $0 }
                        ), prompt: Text("Label"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 160)
                    }
                }
            } header: {
                Text("TRIGGER & CUSTOMIZATION")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if selectedIndex >= slices.count { selectedIndex = 0 }
        }
    }

    // MARK: - Interactive Ring

    private var interactiveRingView: some View {
        let count = max(1, slices.count)
        let step = 360.0 / Double(count)
        let iconR = (innerR + outerR) * 0.5

        return ZStack {
            Circle()
                .fill(Color(nsColor: .controlBackgroundColor))
                .frame(width: outerR * 2, height: outerR * 2)
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.08), radius: 8, y: 3)

            ForEach(Array(slices.enumerated()), id: \.element.id) { idx, slice in
                let startDeg = -90.0 + Double(idx) * step - step / 2.0
                let endDeg = startDeg + step
                let midRad = (startDeg + step / 2.0) * .pi / 180.0
                let hot = isHighlighted(idx)

                RadialDiagramWedge(
                    startAngle: .degrees(startDeg + 1.2),
                    endAngle: .degrees(endDeg - 1.2),
                    innerRadius: innerR + 2,
                    outerRadius: outerR - 3
                )
                .fill(hot ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.05))
                .allowsHitTesting(false)

                Image(systemName: slice.symbol)
                    .font(.system(size: hot ? 14 : 12.5, weight: .semibold))
                    .foregroundStyle(hot ? Color.white : Color.primary.opacity(0.78))
                    .position(
                        x: ringSize * 0.5 + cos(midRad) * iconR,
                        y: ringSize * 0.5 + sin(midRad) * iconR
                    )
                    .allowsHitTesting(false)
            }

            Circle()
                .fill(Color(nsColor: .windowBackgroundColor))
                .frame(width: innerR * 2, height: innerR * 2)
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                )
                .overlay(
                    VStack(spacing: 1) {
                        if let idx = activeIndex, slices.indices.contains(idx) {
                            Image(systemName: slices[idx].symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                            Text("\(idx + 1)")
                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                )
                .allowsHitTesting(false)
        }
        .frame(width: ringSize, height: ringSize)
        .contentShape(Circle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let pt):
                hoveredIndex = ringSliceIndex(at: pt, count: count)
            case .ended:
                hoveredIndex = nil
            }
        }
        .onTapGesture {
            if let idx = hoveredIndex, slices.indices.contains(idx) {
                withAnimation(.easeInOut(duration: 0.12)) {
                    selectedIndex = idx
                }
            }
        }
        .opacity(store.config.radialEnabled ? 1.0 : 0.65)
    }

    private func ringSliceIndex(at pt: CGPoint, count: Int) -> Int? {
        let dx = pt.x - ringSize * 0.5
        let dy = pt.y - ringSize * 0.5
        let dist = hypot(dx, dy)
        guard dist >= innerR && dist <= outerR + 4 else { return nil }
        var deg = atan2(dy, dx) * 180.0 / .pi + 90.0
        let step = 360.0 / Double(count)
        deg += step * 0.5
        while deg < 0 { deg += 360.0 }
        while deg >= 360.0 { deg -= 360.0 }
        return Int(deg / step) % count
    }

    // MARK: - Pill Dropdown (Overlay Pattern — Preserves Full Styling Inside .formStyle(.grouped))

    private func slicePillControl(idx: Int) -> some View {
        let slice = slices[idx]
        let hot = isHighlighted(idx)

        return HStack(spacing: 7) {
            Text("\(idx + 1)")
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(hot ? Color.accentColor : .secondary)
                .frame(width: 14)

            Image(systemName: slice.symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hot ? Color.accentColor : .secondary)
                .frame(width: 16)

            Text(slice.label)
                .font(.system(size: 12.5, weight: hot ? .semibold : .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(width: columnWidth, height: pillHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(hot ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: hot ? 1.5 : 1)
        )
        .overlay(
            Menu {
                ForEach(RadialSlice.catalog, id: \.action) { item in
                    Button {
                        store.config.radialSlices[idx].action = item.action
                        if store.config.radialSlices[idx].label == "New" ||
                            RadialSlice.catalog.contains(where: { $0.label == store.config.radialSlices[idx].label }) {
                            store.config.radialSlices[idx].label = item.label
                        }
                        selectedIndex = idx
                    } label: {
                        HStack {
                            Text(item.label)
                            if slice.action == item.action {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Color.clear
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        )
        .onHover { inside in
            hoveredIndex = inside ? idx : (hoveredIndex == idx ? nil : hoveredIndex)
        }
    }

    private func rowY(position: Int, total: Int, height: CGFloat) -> CGFloat {
        let totalH = CGFloat(total) * pillHeight + CGFloat(max(0, total - 1)) * pillGap
        let topY = (height - totalH) * 0.5
        return topY + CGFloat(position) * (pillHeight + pillGap) + pillHeight * 0.5
    }

    private func launchRadialPreview() {
        store.saveAndReload()
        guard let exe = Bundle.main.executableURL else { return }
        let proc = Process()
        proc.executableURL = exe
        proc.arguments = ["--radial"]
        try? proc.run()
    }
}
