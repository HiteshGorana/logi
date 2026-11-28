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
    @State private var isRecordingHotkey: Bool = false
    @State private var keyMonitor: Any? = nil

    private let ringSize: CGFloat = 186
    private let outerR: CGFloat = 86
    private let innerR: CGFloat = 33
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

    private static let trackpadTriggerOptions: [(id: String, label: String)] = [
        ("none",               "None"),
        ("tap_3",              "3-Finger Tap"),
        ("tap_4",              "4-Finger Tap"),
        ("click_3",            "3-Finger Click"),
        ("click_4",            "4-Finger Click"),
        ("tap_1_top_right",    "Top-Right Corner Tap"),
        ("tap_1_top_left",     "Top-Left Corner Tap"),
        ("tap_1_bottom_right", "Bottom-Right Corner Tap"),
        ("tap_1_bottom_left",  "Bottom-Left Corner Tap"),
        ("swipe_3_up",         "3-Finger Swipe Up"),
        ("swipe_3_down",       "3-Finger Swipe Down"),
    ]

    private var currentTrackpadTrigger: String {
        for opt in Self.trackpadTriggerOptions where opt.id != "none" {
            if store.config.trackpadGestures[opt.id] == "radial_menu" {
                return opt.id
            }
        }
        return "none"
    }

    private func setTrackpadTrigger(_ key: String) {
        for (k, v) in store.config.trackpadGestures where v == "radial_menu" {
            store.config.trackpadGestures.removeValue(forKey: k)
        }
        if key != "none" {
            store.config.trackpadEnabled = true
            store.config.trackpadGestures[key] = "radial_menu"
        }
    }

    var body: some View {
        Form {
            // MARK: Hero Interactive Actions Ring Diagram
            Section {
                VStack(spacing: 10) {
                    ZStack {
                        // 1. Leader lines from pill inner edges to slice outer edges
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
                                        ? Color.accentColor.opacity(0.82)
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

                            Spacer(minLength: 10)

                            interactiveRingView

                            Spacer(minLength: 10)

                            VStack(spacing: pillGap) {
                                ForEach(rightIndices, id: \.self) { idx in
                                    slicePillControl(idx: idx)
                                }
                            }
                            .frame(width: columnWidth)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 228, maxHeight: 228)

                    // Action bar below diagram
                    HStack(spacing: 8) {
                        Text("Hover or click any slice · reorder or assign actions")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Spacer()

                        // Reorder selected slice counter-clockwise / clockwise
                        if slices.count > 1, slices.indices.contains(selectedIndex) {
                            HStack(spacing: 2) {
                                Button {
                                    moveSelectedSlice(by: -1)
                                } label: {
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("Move slice \(selectedIndex + 1) counter-clockwise")

                                Button {
                                    moveSelectedSlice(by: 1)
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("Move slice \(selectedIndex + 1) clockwise")
                            }
                        }

                        if slices.count < 8 {
                            Button {
                                store.config.radialSlices.append(RadialSlice(label: "New", action: "mission_control"))
                                selectedIndex = store.config.radialSlices.count - 1
                            } label: {
                                Label("Add", systemImage: "plus")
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

                // Click-to-record Global Hotkey
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Global Hotkey")
                            .font(.body)
                        Text("Click to record any shortcut (Esc to cancel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Button {
                            toggleHotkeyRecording()
                        } label: {
                            HStack(spacing: 5) {
                                if isRecordingHotkey {
                                    Circle().fill(Color.red).frame(width: 6, height: 6)
                                    Text("Press keys…")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(Color.accentColor)
                                } else {
                                    Text(formatShortcutDisplay(store.config.radialShortcut))
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(.primary)
                                }
                            }
                            .padding(.horizontal, 11)
                            .frame(minWidth: 112, minHeight: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isRecordingHotkey ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(isRecordingHotkey ? Color.accentColor : Color.primary.opacity(0.16), lineWidth: isRecordingHotkey ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)

                        if !store.config.radialShortcut.isEmpty && store.config.radialShortcut != "none" {
                            Button {
                                stopHotkeyRecording()
                                store.config.radialShortcut = "none"
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Clear global hotkey")
                        }
                    }
                }

                // Direct MX Master Mouse Button Trigger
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

                // Direct Trackpad Gesture Trigger
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Trackpad Gesture")
                            .font(.body)
                        Text("Trigger the Actions Ring from MacBook / Magic Trackpad (auto-enables Trackpad)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { currentTrackpadTrigger },
                        set: { setTrackpadTrigger($0) }
                    )) {
                        ForEach(Self.trackpadTriggerOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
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
        .onDisappear {
            stopHotkeyRecording()
        }
    }

    // MARK: - Interactive Ring

    private var interactiveRingView: some View {
        let count = max(1, slices.count)
        let step = 360.0 / Double(count)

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
                let sliceOuter = hot ? outerR + 3.0 : outerR - 3.0
                let iconR = (innerR + sliceOuter) * 0.5

                RadialDiagramWedge(
                    startAngle: .degrees(startDeg + 1.2),
                    endAngle: .degrees(endDeg - 1.2),
                    innerRadius: innerR + 2,
                    outerRadius: sliceOuter
                )
                .fill(hot ? Color.accentColor.opacity(0.88) : Color.primary.opacity(0.05))
                .animation(.easeOut(duration: 0.10), value: hot)
                .allowsHitTesting(false)

                Image(systemName: slice.symbol)
                    .font(.system(size: hot ? 14.5 : 12.5, weight: .semibold))
                    .foregroundStyle(hot ? Color.white : Color.primary.opacity(0.78))
                    .position(
                        x: ringSize * 0.5 + cos(midRad) * iconR,
                        y: ringSize * 0.5 + sin(midRad) * iconR
                    )
                    .allowsHitTesting(false)
            }

            // Center hub showing active slice icon + short label
            Circle()
                .fill(Color(nsColor: .windowBackgroundColor))
                .frame(width: innerR * 2, height: innerR * 2)
                .overlay(
                    Circle()
                        .stroke(activeIndex != nil ? Color.accentColor.opacity(0.4) : Color.primary.opacity(0.14), lineWidth: 1)
                )
                .overlay(
                    VStack(spacing: 1) {
                        if let idx = activeIndex, slices.indices.contains(idx) {
                            Image(systemName: slices[idx].symbol)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                            Text(slices[idx].label)
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .frame(maxWidth: innerR * 1.75)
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
        guard dist >= innerR && dist <= outerR + 6 else { return nil }
        var deg = atan2(dy, dx) * 180.0 / .pi + 90.0
        let step = 360.0 / Double(count)
        deg += step * 0.5
        while deg < 0 { deg += 360.0 }
        while deg >= 360.0 { deg -= 360.0 }
        return Int(deg / step) % count
    }

    // MARK: - Grouped Pill Dropdown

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
                ForEach(RadialSlice.catalogGroups, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.items, id: \.action) { item in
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

    // MARK: - Helpers

    private func moveSelectedSlice(by delta: Int) {
        let n = store.config.radialSlices.count
        guard n > 1, store.config.radialSlices.indices.contains(selectedIndex) else { return }
        let target = (selectedIndex + delta + n) % n
        withAnimation(.easeInOut(duration: 0.14)) {
            store.config.radialSlices.swapAt(selectedIndex, target)
            selectedIndex = target
        }
    }

    private func toggleHotkeyRecording() {
        if isRecordingHotkey {
            stopHotkeyRecording()
        } else {
            isRecordingHotkey = true
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
                if ev.keyCode == 53 {
                    stopHotkeyRecording()
                    return nil
                }
                if let spec = shortcutSpec(from: ev) {
                    store.config.radialShortcut = spec
                    stopHotkeyRecording()
                }
                return nil
            }
        }
    }

    private func stopHotkeyRecording() {
        isRecordingHotkey = false
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
    }

    private func shortcutSpec(from event: NSEvent) -> String? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var parts: [String] = []
        if flags.contains(.control) { parts.append("ctrl") }
        if flags.contains(.option)  { parts.append("opt") }
        if flags.contains(.shift)   { parts.append("shift") }
        if flags.contains(.command) { parts.append("cmd") }
        guard !parts.isEmpty else { return nil }

        let keyName: String?
        switch event.keyCode {
        case 36: keyName = "return"
        case 48: keyName = "tab"
        case 49: keyName = "space"
        case 51: keyName = "delete"
        case 123: keyName = "left"
        case 124: keyName = "right"
        case 125: keyName = "down"
        case 126: keyName = "up"
        default:
            let ch = event.charactersIgnoringModifiers?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            keyName = ch.count == 1 ? ch : nil
        }
        guard let keyName else { return nil }
        parts.append(keyName)
        return parts.joined(separator: "+")
    }

    private func formatShortcutDisplay(_ spec: String) -> String {
        let trimmed = spec.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "none" { return "Click to record" }
        let parts = trimmed.split(separator: "+").map(String.init)
        var mods: [String] = []
        var key = ""
        for p in parts {
            switch p {
            case "ctrl", "control": mods.append("⌃")
            case "opt", "alt", "option": mods.append("⌥")
            case "shift": mods.append("⇧")
            case "cmd", "command": mods.append("⌘")
            case "space": key = "Space"
            case "return", "enter": key = "↩"
            case "tab": key = "⇥"
            case "delete", "backspace": key = "⌫"
            case "left": key = "←"
            case "right": key = "→"
            case "up": key = "↑"
            case "down": key = "↓"
            default: key = p.uppercased()
            }
        }
        return mods.isEmpty ? key : mods.joined(separator: " ") + " + " + key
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
