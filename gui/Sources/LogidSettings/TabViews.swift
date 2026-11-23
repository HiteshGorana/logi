import ApplicationServices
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
    private enum FocusField: Hashable {
        case dpi
        case threshold
    }

    @ObservedObject var store: ConfigStore
    @FocusState private var focusedField: FocusField?
    @State private var lastFocusedField: FocusField? = nil
    @State private var customPresets: [Double] = []
    @State private var showingAddPreset: Bool = false
    @State private var newPresetText: String = ""
    @State private var dpiText: String = ""
    @State private var thresholdText: String = ""
    @State private var isRefreshing: Bool = false
    @State private var updatedJustNow: Bool = false
    @State private var hoveredThumbMenu: Bool = false

    private static let defaultDPI: Double = 1600
    private static let defaultSmartshiftMode: String = "ratchet"
    private static let defaultSmartshiftThreshold: Double = 30
    private static let defaultInvertScroll: Bool = true
    private static let defaultHires: Bool = false
    private static let defaultThumbwheelMode: String = "volume"
    private static let defaultInvertThumbwheel: Bool = false
    private static let basePresets: [Double] = [800, 1200, 1600, 2400, 4000]
    private static let controlColumnWidth: CGFloat = 290
    private static let valueFieldWidth: CGFloat = 54
    private static let unitSuffixWidth: CGFloat = 28

    private var allPresets: [Double] {
        Array(Set(Self.basePresets + customPresets)).sorted()
    }

    private var isConnected: Bool {
        !store.live.name.isEmpty && store.live.name != "No device detected"
    }

    private var connectionChipText: String {
        guard isConnected else { return "Disconnected" }
        let t = store.live.transport.isEmpty ? "BLE" : store.live.transport
        return "Connected · \(t)"
    }

    private var isFreeSpin: Bool {
        store.config.smartshiftMode == "freespin"
    }

    private var thumbActionIsNone: Bool {
        store.config.thumbwheelMode.isEmpty || store.config.thumbwheelMode == "none"
    }

    private func thumbActionLabel(_ mode: String) -> String {
        switch mode {
        case "volume":     return "Volume Up / Down"
        case "horizontal": return "Horizontal Scroll"
        case "none":       return "None"
        default:           return mode
        }
    }

    private func thumbActionSymbol(_ mode: String) -> String {
        switch mode {
        case "volume":     return "speaker.wave.2"
        case "horizontal": return "arrow.left.and.right"
        case "none":       return "minus.circle"
        default:           return "dial.medium"
        }
    }

    var body: some View {
        Form {
            // MARK: Connected Device
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(symbol: "computermouse.fill", color: .blue)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(store.live.name)
                                .font(.headline)
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(isConnected ? Color.green : Color.secondary.opacity(0.45))
                                    .frame(width: 6, height: 6)
                                Text(connectionChipText)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(isConnected ? .primary : .secondary)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                        Text("HID++ 2.0")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    if let bat = store.live.battery {
                        let critical = bat <= 20
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Image(systemName: store.live.charging ? "battery.100.bolt" : (critical ? "battery.25" : "battery.75"))
                                .font(.callout)
                            Text("\(bat)%")
                                .font(.callout.monospacedDigit())
                            if critical {
                                Text("· Low battery")
                                    .font(.caption.weight(.medium))
                            }
                        }
                        .foregroundStyle(critical ? .red : .secondary)
                    }

                    VStack(alignment: .trailing, spacing: 2) {
                        Button {
                            triggerRefresh()
                        } label: {
                            HStack(spacing: 5) {
                                if isRefreshing {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.75)
                                }
                                Text("Refresh")
                            }
                        }
                        .controlSize(.small)
                        .disabled(isRefreshing)

                        if updatedJustNow && !isRefreshing {
                            Text("Updated just now")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .transition(.opacity)
                        }
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("CONNECTED DEVICE")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Tracking & SmartShift
            Section {
                // Pointer Speed (DPI)
                HStack(alignment: .center, spacing: 12) {
                    rowLabel(
                        "Pointer Speed",
                        subtext: "Hardware sensor sensitivity (default 1600 DPI)",
                        isModified: Int(store.config.dpi) != Int(Self.defaultDPI)
                    ) {
                        store.config.dpi = Self.defaultDPI
                        dpiText = "\(Int(Self.defaultDPI))"
                    }
                    Spacer(minLength: 8)
                    HStack(alignment: .center, spacing: 8) {
                        VStack(spacing: 2) {
                            Slider(
                                value: Binding(
                                    get: { store.config.dpi },
                                    set: {
                                        let rounded = ($0 / 100.0).rounded() * 100.0
                                        store.config.dpi = min(max(rounded, 200), 8000)
                                        dpiText = "\(Int(store.config.dpi))"
                                    }
                                ),
                                in: 200...8000
                            )
                            HStack {
                                Text("200")
                                Spacer()
                                Text("8000")
                            }
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)

                        HStack(spacing: 4) {
                            TextField("", text: $dpiText)
                                .textFieldStyle(.roundedBorder)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.trailing)
                                .frame(width: Self.valueFieldWidth)
                                .focused($focusedField, equals: .dpi)
                                .onSubmit {
                                    commitDPIText()
                                    focusedField = nil
                                    NSApp.keyWindow?.makeFirstResponder(nil)
                                }
                                .onExitCommand {
                                    dpiText = "\(Int(store.config.dpi))"
                                    focusedField = nil
                                    NSApp.keyWindow?.makeFirstResponder(nil)
                                }
                            Text("DPI")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .frame(width: Self.unitSuffixWidth, alignment: .leading)
                        }
                    }
                    .frame(width: Self.controlColumnWidth, alignment: .trailing)
                }
                .padding(.vertical, 2)

                // DPI Presets
                HStack(alignment: .center, spacing: 12) {
                    rowLabel("DPI Presets", subtext: "Quick-switch sensor sensitivity")
                    Spacer(minLength: 8)
                    HStack(spacing: 5) {
                        ForEach(allPresets, id: \.self) { preset in
                            let selected = Int(store.config.dpi) == Int(preset)
                            Button {
                                store.config.dpi = preset
                                dpiText = "\(Int(preset))"
                            } label: {
                                Text("\(Int(preset))")
                                    .font(.caption.monospacedDigit().weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? .white : .primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(selected ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(selected ? Color.accentColor : Color.primary.opacity(0.16), lineWidth: 0.8)
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            newPresetText = "\(Int(store.config.dpi))"
                            showingAddPreset = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 26, height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(Color.primary.opacity(0.16), lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Add custom DPI preset")
                        .popover(isPresented: $showingAddPreset, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Add DPI Preset")
                                    .font(.caption.weight(.semibold))
                                HStack(spacing: 6) {
                                    TextField("200–8000", text: $newPresetText)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 90)
                                        .onSubmit { addCustomPreset() }
                                    Button("Add") { addCustomPreset() }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                }
                            }
                            .padding(12)
                        }
                    }
                    .frame(width: Self.controlColumnWidth, alignment: .trailing)
                }
                .padding(.vertical, 2)

                // SmartShift Mode
                HStack(alignment: .center, spacing: 12) {
                    rowLabel(
                        "SmartShift Mode",
                        subtext: "Ratchet gives notched precision; Free-Spin coasts smoothly",
                        isModified: store.config.smartshiftMode != Self.defaultSmartshiftMode
                    ) {
                        store.config.smartshiftMode = Self.defaultSmartshiftMode
                    }
                    Spacer(minLength: 8)
                    smartShiftSegmentedControl
                        .frame(width: Self.controlColumnWidth)
                }
                .padding(.vertical, 2)

                // Auto-Disengage Threshold
                HStack(alignment: .center, spacing: 12) {
                    rowLabel(
                        "Auto-Disengage",
                        subtext: isFreeSpin ? "Inactive in Free-Spin mode" : "Spin speed that switches Ratchet to Free-Spin (255 = Off)",
                        isModified: Int(store.config.smartshiftThreshold) != Int(Self.defaultSmartshiftThreshold)
                    ) {
                        store.config.smartshiftThreshold = Self.defaultSmartshiftThreshold
                        thresholdText = "\(Int(Self.defaultSmartshiftThreshold))"
                    }
                    Spacer(minLength: 8)
                    HStack(alignment: .center, spacing: 8) {
                        VStack(spacing: 2) {
                            Slider(
                                value: Binding(
                                    get: { store.config.smartshiftThreshold },
                                    set: {
                                        let rounded = ($0 / 5.0).rounded() * 5.0
                                        store.config.smartshiftThreshold = min(max(rounded, 1), 255)
                                        thresholdText = Int(store.config.smartshiftThreshold) == 255 ? "Off" : "\(Int(store.config.smartshiftThreshold))"
                                    }
                                ),
                                in: 1...255
                            )
                            HStack {
                                Text("1")
                                Spacer()
                                Text("255")
                            }
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)

                        HStack(spacing: 4) {
                            TextField("", text: $thresholdText)
                                .textFieldStyle(.roundedBorder)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.trailing)
                                .frame(width: Self.valueFieldWidth)
                                .focused($focusedField, equals: .threshold)
                                .onSubmit {
                                    commitThresholdText()
                                    focusedField = nil
                                    NSApp.keyWindow?.makeFirstResponder(nil)
                                }
                                .onExitCommand {
                                    thresholdText = Int(store.config.smartshiftThreshold) == 255 ? "Off" : "\(Int(store.config.smartshiftThreshold))"
                                    focusedField = nil
                                    NSApp.keyWindow?.makeFirstResponder(nil)
                                }
                            Text("")
                                .frame(width: Self.unitSuffixWidth, alignment: .leading)
                        }
                    }
                    .frame(width: Self.controlColumnWidth, alignment: .trailing)
                }
                .padding(.vertical, 2)
                .disabled(isFreeSpin)
                .opacity(isFreeSpin ? 0.40 : 1.0)
            } header: {
                Text("TRACKING & SMARTSHIFT")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Scroll & Thumb Wheel
            Section {
                HStack(alignment: .center, spacing: 12) {
                    rowLabel(
                        "Invert Mouse Scroll (Hardware)",
                        subtext: "Reverses mouse scroll wheel only, leaving trackpad natural scroll untouched",
                        isModified: store.config.invertScroll != Self.defaultInvertScroll
                    ) {
                        store.config.invertScroll = Self.defaultInvertScroll
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: $store.config.invertScroll)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .padding(.vertical, 2)

                HStack(alignment: .center, spacing: 12) {
                    rowLabel(
                        "Hi-Res Wheel Multiplier",
                        subtext: "Enables high-resolution scroll ticks (keep off for MX Master 2S over BLE)",
                        isModified: store.config.hires != Self.defaultHires
                    ) {
                        store.config.hires = Self.defaultHires
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: $store.config.hires)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .padding(.vertical, 2)

                HStack(alignment: .center, spacing: 12) {
                    rowLabel(
                        "Thumb Wheel Action",
                        subtext: "Action mapped to the side thumb scroll wheel",
                        isModified: store.config.thumbwheelMode != Self.defaultThumbwheelMode
                    ) {
                        store.config.thumbwheelMode = Self.defaultThumbwheelMode
                    }
                    Spacer(minLength: 8)
                    thumbWheelPillMenu
                        .frame(width: Self.controlColumnWidth, alignment: .trailing)
                }
                .padding(.vertical, 2)

                HStack(alignment: .center, spacing: 12) {
                    rowLabel(
                        "Invert Thumb Wheel",
                        subtext: thumbActionIsNone ? "Disabled when Thumb Wheel Action is None" : "Reverses thumb wheel direction",
                        isModified: store.config.invertThumbwheel != Self.defaultInvertThumbwheel
                    ) {
                        store.config.invertThumbwheel = Self.defaultInvertThumbwheel
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: $store.config.invertThumbwheel)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .padding(.vertical, 2)
                .disabled(thumbActionIsNone)
                .opacity(thumbActionIsNone ? 0.40 : 1.0)
            } header: {
                Text("SCROLL & THUMB WHEEL")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .focusable(false)
        .onAppear {
            dpiText = "\(Int(store.config.dpi))"
            thresholdText = Int(store.config.smartshiftThreshold) == 255 ? "Off" : "\(Int(store.config.smartshiftThreshold))"
            focusedField = nil
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
                focusedField = nil
            }
        }
        .onChange(of: focusedField) { newVal in
            if lastFocusedField == .dpi && newVal != .dpi {
                commitDPIText()
            } else if lastFocusedField == .threshold && newVal != .threshold {
                commitThresholdText()
            }
            lastFocusedField = newVal
        }
        .onChange(of: store.config.dpi) { newVal in
            let s = "\(Int(newVal))"
            if dpiText != s { dpiText = s }
        }
        .onChange(of: store.config.smartshiftThreshold) { newVal in
            let s = Int(newVal) == 255 ? "Off" : "\(Int(newVal))"
            if thresholdText != s { thresholdText = s }
        }
    }

    private func rowLabel(
        _ title: String,
        subtext: String,
        isModified: Bool = false,
        onReset: (() -> Void)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                if isModified, let onReset {
                    Button("Reset") {
                        withAnimation(.easeInOut(duration: 0.14)) { onReset() }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 12))
                }
            }
            Text(subtext)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private var smartShiftSegmentedControl: some View {
        HStack(spacing: 3) {
            ForEach([("ratchet", "Ratchet", "dial.low"), ("freespin", "Free-Spin", "wind")], id: \.0) { mode, label, icon in
                let selected = store.config.smartshiftMode == mode
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        store.config.smartshiftMode = mode
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: icon)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(label)
                            .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    }
                    .foregroundStyle(selected ? .white : .primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(selected ? Color.accentColor : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.16), lineWidth: 0.8)
        )
    }

    private var thumbWheelPillMenu: some View {
        let isNone = thumbActionIsNone
        return HStack(spacing: 4) {
            Image(systemName: thumbActionSymbol(store.config.thumbwheelMode))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isNone ? .secondary : Color.accentColor)
                .frame(width: 22, alignment: .center)
            Text(thumbActionLabel(store.config.thumbwheelMode))
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(isNone ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary.opacity(hoveredThumbMenu ? 0.95 : 0.55))
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .frame(width: Self.controlColumnWidth)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(hoveredThumbMenu ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(hoveredThumbMenu ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.16), lineWidth: hoveredThumbMenu ? 1.1 : 0.8)
        )
        .overlay {
            Menu {
                Section("Audio") {
                    Button {
                        store.config.thumbwheelMode = "volume"
                    } label: {
                        if store.config.thumbwheelMode == "volume" {
                            Label("Volume Up / Down", systemImage: "checkmark")
                        } else {
                            Text("Volume Up / Down")
                        }
                    }
                }
                Section("Scrolling") {
                    Button {
                        store.config.thumbwheelMode = "horizontal"
                    } label: {
                        if store.config.thumbwheelMode == "horizontal" {
                            Label("Horizontal Scroll", systemImage: "checkmark")
                        } else {
                            Text("Horizontal Scroll")
                        }
                    }
                }
                Divider()
                Button {
                    store.config.thumbwheelMode = "none"
                } label: {
                    if store.config.thumbwheelMode == "none" {
                        Label("None", systemImage: "checkmark")
                    } else {
                        Text("None")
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
        .onHover { hoveredThumbMenu = $0 }
    }

    private func triggerRefresh() {
        isRefreshing = true
        updatedJustNow = false
        store.refreshLive()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(.easeInOut(duration: 0.2)) {
                isRefreshing = false
                updatedJustNow = true
            }
        }
    }

    private func commitDPIText() {
        if let v = Double(dpiText) {
            let clamped = min(max(v.rounded(), 200), 8000)
            store.config.dpi = clamped
            dpiText = "\(Int(clamped))"
        } else {
            dpiText = "\(Int(store.config.dpi))"
        }
    }

    private func commitThresholdText() {
        if thresholdText.trimmingCharacters(in: .whitespaces).lowercased() == "off" {
            store.config.smartshiftThreshold = 255
            thresholdText = "Off"
        } else if let v = Double(thresholdText) {
            let clamped = min(max(v.rounded(), 1), 255)
            store.config.smartshiftThreshold = clamped
            thresholdText = Int(clamped) == 255 ? "Off" : "\(Int(clamped))"
        } else {
            thresholdText = Int(store.config.smartshiftThreshold) == 255 ? "Off" : "\(Int(store.config.smartshiftThreshold))"
        }
    }

    private func addCustomPreset() {
        if let v = Double(newPresetText) {
            let clamped = min(max(v.rounded(), 200), 8000)
            if !allPresets.contains(clamped) {
                customPresets.append(clamped)
            }
            store.config.dpi = clamped
            dpiText = "\(Int(clamped))"
        }
        showingAddPreset = false
    }
}

// MARK: - 2. Gestures Tab (Spatial Thumb Pad)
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
    @State private var isScanning: Bool = false
    @State private var hoveredMenu: Bool = false

    private var isConnected: Bool {
        !store.live.keyboardName.isEmpty && store.live.keyboardName != "No keyboard detected"
    }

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

    private func actionSymbol(for mode: String) -> String {
        switch mode {
        case "native": return "keyboard"
        case "exec": return "terminal"
        case "launchpad": return "square.grid.3x3"
        case "mission_control": return "squares.leading.rectangle"
        case "app_expose": return "rectangle.3.group"
        case "show_desktop": return "menubar.dock.rectangle"
        case "space_left": return "arrow.left.to.line"
        case "space_right": return "arrow.right.to.line"
        case "space_next_loop": return "arrow.triangle.2.circlepath"
        case "play_pause": return "playpause"
        case "next_track": return "forward.end"
        case "prev_track": return "backward.end"
        case "vol_up": return "speaker.wave.3"
        case "vol_down": return "speaker.wave.1"
        case "mute": return "speaker.slash"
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
        let isCustomized = actionMode(for: key.id) != "native"
        return Button {
            withAnimation(.easeInOut(duration: 0.12)) {
                selectedKeyID = key.id
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Text(key.shortLabel)
                    .font(.system(size: 8.5, weight: isSelected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .lineLimit(1)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(isSelected ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .stroke(
                                isSelected ? Color.accentColor : Color.primary.opacity(0.14),
                                lineWidth: isSelected ? 1.2 : 0.75
                            )
                    )
                    .shadow(color: .black.opacity(isSelected ? 0.18 : 0.05), radius: isSelected ? 2 : 0.5, y: 1)

                if isCustomized && !isSelected {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 5, height: 5)
                        .padding(2.5)
                }
            }
        }
        .buttonStyle(.plain)
        .help("\(key.title) — \(actionSummary(for: key.id))")
    }

    private func staticKeyCap(_ label: String, width: CGFloat = 22, tooltip: String) -> some View {
        Text(label)
            .font(.system(size: 7.5, weight: .medium, design: .rounded))
            .foregroundStyle(.tertiary)
            .frame(width: width, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 0.5)
            )
            .help(tooltip)
    }

    private var customizedKeys: [MXKeySpec] {
        mxKeysTopRow.filter { actionMode(for: $0.id) != "native" }
    }

    var body: some View {
        Form {
            // MARK: Connected Keyboard
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(symbol: "keyboard.fill", color: isConnected ? .blue : .gray)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.live.keyboardName)
                            .font(.system(size: 15, weight: .medium))
                        Text(store.live.keyboardTransport.isEmpty
                             ? "Connect MX Keys via Bluetooth or Bolt"
                             : "\(store.live.keyboardTransport) · HID++ 2.0")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let bat = store.live.keyboardBattery {
                        Label("\(bat)%", systemImage: store.live.keyboardCharging ? "battery.100.bolt" : "battery.75")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(bat <= 20 ? .red : .secondary)
                    }
                    if !isConnected {
                        Button {
                            isScanning = true
                            store.refreshLive()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                isScanning = false
                            }
                        } label: {
                            HStack(spacing: 5) {
                                if isScanning {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.75)
                                }
                                Text("Scan again")
                            }
                        }
                        .controlSize(.small)
                        .disabled(isScanning)
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("CONNECTED KEYBOARD")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Top-Row Keys
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    // MX Keys Top-Row Key Map
                    HStack(spacing: 2.5) {
                        staticKeyCap("Esc", width: 22, tooltip: "Esc — not programmable")
                        ForEach(mxKeysTopRow.filter { !$0.isNumpad }) { key in
                            keyCap(key)
                        }
                        Spacer().frame(width: 4)
                        HStack(spacing: 2) {
                            staticKeyCap("1", width: 15, tooltip: "Easy-Switch 1 — not programmable")
                            staticKeyCap("2", width: 15, tooltip: "Easy-Switch 2 — not programmable")
                            staticKeyCap("3", width: 15, tooltip: "Easy-Switch 3 — not programmable")
                        }
                        Spacer().frame(width: 4)
                        ForEach(mxKeysTopRow.filter { $0.isNumpad }) { key in
                            keyCap(key)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.primary.opacity(0.03))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
                    )

                    // Selected Key Inspector
                    if let sel = mxKeysTopRow.first(where: { $0.id == selectedKeyID }) {
                        let mode = actionMode(for: sel.id)
                        let isCustom = mode != "native"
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

                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(sel.title)
                                        .font(.system(size: 15, weight: .medium))
                                    if isCustom {
                                        Button("Reset key") {
                                            withAnimation(.easeInOut(duration: 0.14)) {
                                                store.config.mxKeysRemap.removeValue(forKey: sel.id)
                                            }
                                        }
                                        .buttonStyle(.link)
                                        .font(.system(size: 12))
                                    }
                                }
                                Text("\(sel.shortLabel) · \(sel.isNumpad ? "Numpad top utility row" : "Main function row")")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            keyActionPillMenu(mode: mode, summary: actionSummary(for: sel.id), selection: modeBinding)
                        }

                        if mode == "exec" {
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

                    // Customized Keys Strip
                    if !customizedKeys.isEmpty {
                        Divider()
                        HStack(spacing: 6) {
                            Text("Customized:")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(customizedKeys) { key in
                                HStack(spacing: 4) {
                                    Button {
                                        selectedKeyID = key.id
                                    } label: {
                                        Text("\(key.shortLabel) → \(actionSummary(for: key.id))")
                                            .font(.caption2)
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        withAnimation(.easeInOut(duration: 0.14)) {
                                            store.config.mxKeysRemap.removeValue(forKey: key.id)
                                        }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(Color.accentColor.opacity(0.75))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Reset \(key.shortLabel)")
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.10), in: Capsule())
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
                .opacity(isConnected ? 1.0 : 0.50)
            } header: {
                HStack {
                    Text("TOP-ROW KEYS (17 PROGRAMMABLE)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !customizedKeys.isEmpty {
                        Text("\(customizedKeys.count) customized")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }

            // MARK: Backlight
            Section {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keyboard Backlight")
                            .font(.system(size: 15))
                        Text("Illuminates keys automatically when hands approach")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $store.config.backlight)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .padding(.vertical, 2)
                .opacity(isConnected ? 1.0 : 0.50)

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Brightness")
                            .font(.system(size: 15))
                        Text("Backlight intensity level (0–7)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(alignment: .center, spacing: 10) {
                        VStack(spacing: 2) {
                            Slider(
                                value: Binding(
                                    get: { Double(store.config.backlightLevel) },
                                    set: { store.config.backlightLevel = Int($0.rounded()) }
                                ),
                                in: 0...7
                            )
                            HStack {
                                Text("0")
                                Spacer()
                                Text("7")
                            }
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .frame(width: 170)

                        Text("\(store.config.backlightLevel) / 7")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.primary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                .padding(.vertical, 2)
                .disabled(!store.config.backlight)
                .opacity((isConnected ? 1.0 : 0.50) * (store.config.backlight ? 1.0 : 0.45))
            } header: {
                Text("BACKLIGHT")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Function Keys & Layout
            Section {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fn Lock")
                            .font(.system(size: 15))
                        Text("Use F1–F12 as standard function keys without holding Fn")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $store.config.fnLock)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .padding(.vertical, 2)
                .opacity(isConnected ? 1.0 : 0.50)

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Host OS Layout")
                            .font(.system(size: 15))
                        Text("Matches modifier key mapping to your operating system")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    hostOSSegmentedControl
                        .frame(width: 220)
                }
                .padding(.vertical, 2)
                .opacity(isConnected ? 1.0 : 0.50)
            } header: {
                Text("FUNCTION KEYS & LAYOUT")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Disable Keys
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Prevent accidental presses of hardware modifier and lock keys")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        disableKeyChip("Caps Lock", mask: 0x01)
                        disableKeyChip("Windows / Cmd", mask: 0x02)
                        disableKeyChip("Scroll Lock", mask: 0x04)
                        disableKeyChip("Insert", mask: 0x08)
                    }
                }
                .padding(.vertical, 2)
                .opacity(isConnected ? 1.0 : 0.50)
            } header: {
                Text("DISABLE KEYS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func keyActionPillMenu(mode: String, summary: String, selection: Binding<String>) -> some View {
        let isCustom = mode != "native"
        return HStack(spacing: 4) {
            Image(systemName: actionSymbol(for: mode))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isCustom ? Color.accentColor : .secondary)
                .frame(width: 22, alignment: .center)
            Text(summary)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(isCustom ? .primary : .secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary.opacity(hoveredMenu ? 0.95 : 0.55))
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .frame(width: 196)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(hoveredMenu ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(hoveredMenu ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.16), lineWidth: hoveredMenu ? 1.1 : 0.8)
        )
        .overlay {
            Menu {
                Button {
                    selection.wrappedValue = "native"
                } label: {
                    if mode == "native" { Label("Native function", systemImage: "checkmark") }
                    else { Text("Native function") }
                }
                Divider()
                Button {
                    selection.wrappedValue = "launchpad"
                } label: {
                    if mode == "launchpad" { Label("Launchpad", systemImage: "checkmark") }
                    else { Text("Launchpad") }
                }
                Button {
                    selection.wrappedValue = "exec"
                } label: {
                    if mode == "exec" { Label("Run Shell Command…", systemImage: "checkmark") }
                    else { Text("Run Shell Command…") }
                }
                Divider()
                ForEach(ActionCatalog.all.filter { $0.id != "none" && $0.id != "launchpad" }, id: \.id) { item in
                    Button {
                        selection.wrappedValue = item.id
                    } label: {
                        if mode == item.id { Label(item.label, systemImage: "checkmark") }
                        else { Text(item.label) }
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
        .onHover { hoveredMenu = $0 }
    }

    private var hostOSSegmentedControl: some View {
        HStack(spacing: 3) {
            ForEach([(0, "macOS", "apple.logo"), (1, "Windows / Linux", "desktopcomputer")], id: \.0) { tag, label, icon in
                let selected = store.config.osLayout == tag
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        store.config.osLayout = tag
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: icon)
                            .font(.system(size: 11, weight: .semibold))
                        Text(label)
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? .white : .primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(selected ? Color.accentColor : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.16), lineWidth: 0.8)
        )
    }

    private func disableKeyChip(_ label: String, mask: Int) -> some View {
        let disabled = (store.config.disableKeysMask & mask) != 0
        return Button {
            withAnimation(.easeInOut(duration: 0.12)) {
                if disabled { store.config.disableKeysMask &= ~mask }
                else { store.config.disableKeysMask |= mask }
            }
        } label: {
            HStack(spacing: 4) {
                if disabled {
                    Image(systemName: "nosign")
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(label)
                    .font(.system(size: 12, weight: disabled ? .semibold : .regular))
            }
            .foregroundStyle(disabled ? .white : .primary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(disabled ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(disabled ? Color.accentColor : Color.primary.opacity(0.16), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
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
    @State private var isRestarting: Bool = false
    @State private var confirmStop: Bool = false
    @State private var accessibilityGranted: Bool = false
    @State private var inputMonitoringGranted: Bool = false
    @State private var daemonPID: Int32? = nil
    @State private var daemonUptime: String = ""
    @State private var hasNewErrors: Bool = false
    @State private var lastSeenErrSize: UInt64 = 0

    private var missingPermissionCount: Int {
        (accessibilityGranted ? 0 : 1) + (inputMonitoringGranted ? 0 : 1)
    }

    private var affectedFeaturesText: String {
        var items: [String] = []
        if !accessibilityGranted {
            items.append("window tiling, snap areas, and global hotkeys")
        }
        if !inputMonitoringGranted {
            items.append("Logitech HID++ mouse & keyboard control")
        }
        return "Affected while missing: " + items.joined(separator: "; ") + "."
    }

    var body: some View {
        Form {
            // MARK: Status Card
            Section {
                HStack(alignment: .center, spacing: 12) {
                    SettingsIconBadge(
                        symbol: "gearshape.2.fill",
                        color: store.live.daemonRunning ? .green : .gray
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(store.live.daemonRunning ? "Background Daemon" : "Daemon stopped")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(store.live.daemonRunning ? .primary : .secondary)

                            if store.live.daemonRunning {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 6, height: 6)
                                    Text(runningChipText)
                                        .font(.caption2.monospacedDigit().weight(.medium))
                                        .foregroundStyle(.primary)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.12), in: Capsule())
                            }
                        }

                        if let path = store.live.daemonBinaryPath {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                            } label: {
                                Text(path)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .buttonStyle(.plain)
                            .help("Click to reveal in Finder")
                            .onHover { inside in
                                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                            }
                        } else {
                            Text("Binary not found — build with `make` first")
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                        }
                    }

                    Spacer()

                    if store.live.daemonRunning {
                        HStack(alignment: .center, spacing: 8) {
                            Button {
                                confirmStop = true
                            } label: {
                                Text("Stop")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.bordered)
                            .disabled(isRestarting)
                            .confirmationDialog(
                                "Stop Background Daemon?",
                                isPresented: $confirmStop,
                                titleVisibility: .visible
                            ) {
                                Button("Stop Daemon", role: .destructive) {
                                    store.stopDaemon()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                                        refreshRuntimeInfo()
                                    }
                                }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("Mouse button remapping, gestures, tiling, and trackpad actions will pause until started again.")
                            }

                            Button {
                                triggerRestart()
                            } label: {
                                HStack(spacing: 5) {
                                    if isRestarting {
                                        ProgressView()
                                            .controlSize(.small)
                                            .scaleEffect(0.75)
                                    }
                                    Text("Restart")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isRestarting)
                        }
                    } else {
                        Button("Start") {
                            store.startDaemon()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                refreshRuntimeInfo()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 2)
                .listRowBackground(store.live.daemonRunning ? nil : Color.secondary.opacity(0.08))
            } header: {
                Text("DAEMON STATUS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Launch at Login
            Section {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("macOS LaunchAgent")
                                .font(.system(size: 15))
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(store.live.daemonInstalled ? Color.green : Color.orange)
                                    .frame(width: 6, height: 6)
                                Text(store.live.daemonInstalled ? "Installed" : "Not installed")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(store.live.daemonInstalled ? .green : .orange)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                (store.live.daemonInstalled ? Color.green : Color.orange).opacity(0.12),
                                in: Capsule()
                            )
                        }
                        Text(store.live.daemonInstalled
                             ? "~/Library/LaunchAgents/com.logid-c.agent.plist"
                             : "Daemon will not start automatically at login")
                            .font(store.live.daemonInstalled ? .system(size: 11.5, design: .monospaced) : .system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if store.live.daemonInstalled {
                        Button("Uninstall", role: .destructive) {
                            store.uninstallDaemon()
                        }
                        .buttonStyle(.bordered)
                        .foregroundStyle(.red)
                    } else {
                        Button("Install at login") {
                            store.installDaemon()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 2)

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show Menu Bar Icon")
                            .font(.system(size: 15))
                        Text("Displays battery level and quick daemon controls in the menu bar")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $store.config.menubarEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .padding(.vertical, 2)
            } header: {
                Text("LAUNCH AT LOGIN")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Permissions
            Section {
                permissionRow(
                    title: "Accessibility",
                    subtext: "Required for window tiling, drag-to-edge snap areas, and global hotkeys",
                    granted: accessibilityGranted,
                    pane: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                )

                permissionRow(
                    title: "Input Monitoring",
                    subtext: "Required for Logitech HID++ mouse & keyboard control",
                    granted: inputMonitoringGranted,
                    pane: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
                )

                if missingPermissionCount > 0 {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                            .padding(.top, 1)
                        Text(affectedFeaturesText)
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                HStack {
                    Text("PERMISSIONS")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if missingPermissionCount > 0 {
                        Text("\(missingPermissionCount) of 2 permissions needed")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                    } else {
                        Label("All granted", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }
            }

            // MARK: Diagnostics
            Section {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Daemon Log")
                            .font(.system(size: 15))
                        Text("~/Library/Logs/logid-c.log")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()

                    HStack(spacing: 6) {
                        diagButton(title: "Open Log", symbol: "doc.text", showDot: false) {
                            if FileManager.default.fileExists(atPath: store.logURL.path) {
                                NSWorkspace.shared.open(store.logURL)
                            } else {
                                store.statusMessage = "No log file yet"
                            }
                        }

                        diagButton(title: "Open Errors", symbol: "exclamationmark.triangle", showDot: hasNewErrors) {
                            if FileManager.default.fileExists(atPath: store.errLogURL.path) {
                                NSWorkspace.shared.open(store.errLogURL)
                                markErrorsSeen()
                            } else {
                                store.statusMessage = "No error log yet"
                            }
                        }

                        diagButton(title: "Copy diagnostics", symbol: "doc.on.doc", showDot: false) {
                            copyDiagnostics()
                        }
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("DIAGNOSTICS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            store.refreshDaemonStatus()
            refreshRuntimeInfo()
            refreshPermissions()
            checkErrorLog()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshDaemonStatus()
            refreshRuntimeInfo()
            refreshPermissions()
            checkErrorLog()
        }
    }

    private var runningChipText: String {
        var parts = ["Running"]
        if !daemonUptime.isEmpty { parts.append(daemonUptime) }
        if let pid = daemonPID { parts.append("PID \(pid)") }
        return parts.joined(separator: " · ")
    }

    private func diagButton(title: String, symbol: String, showDot: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .medium))
                Text(title)
                    .font(.system(size: 12, weight: .regular))
                if showDot {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 6, height: 6)
                }
            }
            .frame(height: 20)
            .padding(.horizontal, 6)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func permissionRow(title: String, subtext: String, granted: Bool, pane: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(.system(size: 15))
                    if granted {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.green.opacity(0.75))
                            Text("Granted")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        HStack(spacing: 3) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.orange)
                            Text("Not granted")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                Text(subtext)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button("Open System Settings") {
                    store.requestPermissions(openPane: pane)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private func triggerRestart() {
        isRestarting = true
        store.restartDaemon()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            isRestarting = false
            refreshRuntimeInfo()
        }
    }

    private func refreshRuntimeInfo() {
        if let pidText = try? String(contentsOfFile: "/tmp/logid-c.pid", encoding: .utf8),
           let pid = Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)),
           pid > 1, kill(pid, 0) == 0 {
            daemonPID = pid
            if let attrs = try? FileManager.default.attributesOfItem(atPath: "/tmp/logid-c.pid"),
               let mod = attrs[.modificationDate] as? Date {
                daemonUptime = formatUptime(Date().timeIntervalSince(mod))
            } else {
                daemonUptime = ""
            }
        } else {
            daemonPID = nil
            daemonUptime = ""
        }
    }

    private func formatUptime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "\(s)s" }
        let m = s / 60
        if m < 60 { return "\(m)m" }
        let h = m / 60
        if h < 24 { return "\(h)h \(m % 60)m" }
        let d = h / 24
        return "\(d)d \(h % 24)h"
    }

    private func refreshPermissions() {
        accessibilityGranted = AXIsProcessTrusted()
        inputMonitoringGranted = CGPreflightListenEventAccess()
    }

    private func checkErrorLog() {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: store.errLogURL.path),
           let size = attrs[.size] as? UInt64, size > 0 {
            hasNewErrors = size > lastSeenErrSize
        } else {
            hasNewErrors = false
        }
    }

    private func markErrorsSeen() {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: store.errLogURL.path),
           let size = attrs[.size] as? UInt64 {
            lastSeenErrSize = size
        }
        hasNewErrors = false
    }

    private func copyDiagnostics() {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let lines = [
            "Logid-C Diagnostics",
            "macOS: \(os)",
            "Daemon: \(store.live.daemonRunning ? runningChipText : "Stopped")",
            "Binary: \(store.live.daemonBinaryPath ?? "Not found")",
            "LaunchAgent: \(store.live.daemonInstalled ? "Installed" : "Not installed")",
            "Accessibility: \(accessibilityGranted ? "Granted" : "Not granted")",
            "Input Monitoring: \(inputMonitoringGranted ? "Granted" : "Not granted")",
            "Device: \(store.live.name) (\(store.live.transport))",
        ]
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        store.statusMessage = "Diagnostics copied"
    }
}
