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

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 0.75)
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

// MARK: - 3. Buttons Tab (Spatial Mouse Diagram)
struct ButtonsTabView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section("MX Master Button Mapping") {
                HStack(alignment: .center, spacing: 18) {
                    // Left Side Thumb Buttons
                    // Left Side: Thumb Wheel, Forward & Back
                    VStack(alignment: .trailing, spacing: 14) {
                        VStack(alignment: .trailing, spacing: 4) {
                            Label("Thumb Wheel", systemImage: "arrow.left.and.right.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("", selection: $store.config.thumbwheelMode) {
                                Text("Horizontal Scroll").tag("default")
                                Text("System Volume").tag("volume")
                            }
                            .labelsHidden()
                            .frame(width: 170)
                        }
                        VStack(alignment: .trailing, spacing: 4) {
                            Label("Forward Button", systemImage: "arrow.right.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.btnForward)
                                .labelsHidden()
                                .frame(width: 170)
                        }
                        VStack(alignment: .trailing, spacing: 4) {
                            Label("Back Button", systemImage: "arrow.left.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.btnBack)
                                .labelsHidden()
                                .frame(width: 170)
                        }
                    }

                    // Center Visual Mouse Schematic
                    ZStack {
                        RoundedRectangle(cornerRadius: 42, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 42, style: .continuous)
                                    .stroke(Color.secondary.opacity(0.32), lineWidth: 1)
                            )

                        // Left-side thumb wheel + Forward/Back + Gesture indicators
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(Color.teal.opacity(0.75))
                                .frame(width: 5, height: 22)
                            Capsule()
                                .fill(Color.accentColor.opacity(0.65))
                                .frame(width: 4, height: 15)
                            Capsule()
                                .fill(Color.accentColor.opacity(0.45))
                                .frame(width: 4, height: 15)
                            Circle()
                                .fill(Color.purple.opacity(0.65))
                                .frame(width: 7, height: 7)
                                .padding(.top, 4)
                        }
                        .offset(x: -46, y: 2)

                        // Top wheel + Mode Shift button
                        VStack(spacing: 8) {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.8))
                                .frame(width: 12, height: 28)
                            Circle()
                                .fill(Color.accentColor.opacity(0.55))
                                .frame(width: 10, height: 10)
                            Spacer()
                            Text("MX")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.bottom, 14)
                        }
                        .padding(.top, 18)
                    }
                    .frame(width: 96, height: 168)

                    // Right Side: Top Wheel, Mode Shift & Gesture Button
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Middle Click (Wheel)", systemImage: "computermouse")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.btnMiddle)
                                .labelsHidden()
                                .frame(width: 170)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Mode Shift Button", systemImage: "dial.low")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.btnModeShift)
                                .labelsHidden()
                                .frame(width: 170)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Gesture Button (Click)", systemImage: "hand.draw")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.gestureClick)
                                .labelsHidden()
                                .frame(width: 170)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 4. Keyboard Tab
struct KeyboardTabView: View {
    @ObservedObject var store: ConfigStore

    private func disableKeyBinding(_ mask: Int) -> Binding<Bool> {
        Binding(
            get: { (store.config.disableKeysMask & mask) != 0 },
            set: { enabled in
                if enabled { store.config.disableKeysMask |= mask }
                else { store.config.disableKeysMask &= ~mask }
            }
        )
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
    @State private var hoveredZone: String? = nil

    var body: some View {
        Form {
            Section("Window Tiling & Snap Areas") {
                Toggle("Enable Window Tiling Shortcuts", isOn: $store.config.tilingEnabled)
                Toggle("Enable Drag-to-Edge Snap Areas", isOn: $store.config.tilingSnapAreas)
                Stepper("Window & Edge Gap: \(store.config.tilingGap) px",
                        value: $store.config.tilingGap, in: 0...64, step: 2)
            }

            Section("Snap Zones Preview") {
                HStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                            )
                        VStack(spacing: 3) {
                            HStack(spacing: 3) {
                                snapBox("TL", "Top-Left Quarter (⌃⌥U)")
                                snapBox("Max", "Maximize (⌃⌥↩)")
                                snapBox("TR", "Top-Right Quarter (⌃⌥I)")
                            }
                            HStack(spacing: 3) {
                                snapBox("Left", "Left Half (⌃⌥←)")
                                Spacer().frame(maxWidth: .infinity)
                                snapBox("Right", "Right Half (⌃⌥→)")
                            }
                            HStack(spacing: 3) {
                                snapBox("BL", "Bottom-Left Quarter (⌃⌥J)")
                                snapBox("Bot", "Bottom Half (⌃⌥↓)")
                                snapBox("BR", "Bottom-Right Quarter (⌃⌥K)")
                            }
                        }
                        .padding(6)
                    }
                    .frame(width: 220, height: 116)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(hoveredZone ?? "Drag any window to an edge or corner")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(hoveredZone != nil ? Color.accentColor : Color.primary)
                        Text("Hover a zone to inspect it. A translucent Apple-blue preview appears before release.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Default Shortcuts") {
                shortcutRow("Maximize", "⌃⌥↩")
                shortcutRow("Left / Right Half", "⌃⌥← / ⌃⌥→")
                shortcutRow("Top / Bottom Half", "⌃⌥↑ / ⌃⌥↓")
                shortcutRow("Center / Restore", "⌃⌥C / ⌃⌥⌫")
            }
        }
        .formStyle(.grouped)
    }

    private func snapBox(_ label: String, _ desc: String) -> some View {
        let isHot = hoveredZone == desc
        return Text(label)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(isHot ? .white : Color.accentColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isHot ? Color.accentColor : Color.accentColor.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .onHover { hovering in
                hoveredZone = hovering ? desc : (hoveredZone == desc ? nil : hoveredZone)
            }
    }

    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            KeycapBadge(text: keys)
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
                    Text("Daemon Log (/tmp/logid-c.log)")
                    Spacer()
                    Button("Open Log") {
                        let url = URL(fileURLWithPath: "/tmp/logid-c.log")
                        if FileManager.default.fileExists(atPath: url.path) {
                            NSWorkspace.shared.open(url)
                        } else {
                            store.statusMessage = "No log file yet"
                        }
                    }
                    Button("Open Errors") {
                        let url = URL(fileURLWithPath: "/tmp/logid-c.err")
                        if FileManager.default.fileExists(atPath: url.path) {
                            NSWorkspace.shared.open(url)
                        } else {
                            store.statusMessage = "No error log yet"
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { store.refreshLive() }
    }
}
