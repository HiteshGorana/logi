import SwiftUI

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

                    BatteryStatusBadge(level: store.live.battery, charging: store.live.charging)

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

