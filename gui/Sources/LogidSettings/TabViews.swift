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

// MARK: - 1. Mouse Tab
struct MouseTabView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section("Connected Device") {
                HStack {
                    Image(systemName: "computermouse.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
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
            }

            Section("Tracking & SmartShift") {
                HStack {
                    Text("Pointer Speed (DPI)")
                    Spacer()
                    Slider(value: $store.config.dpi, in: 200...8000, step: 100)
                        .frame(width: 210)
                    Text("\(Int(store.config.dpi))")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                Picker("SmartShift Mode", selection: $store.config.smartshiftMode) {
                    Text("Ratchet").tag("ratchet")
                    Text("Free-Spin").tag("freespin")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)

                HStack {
                    Text("Auto-Disengage Threshold")
                    Spacer()
                    Slider(value: $store.config.smartshiftThreshold, in: 1...255, step: 5)
                        .frame(width: 210)
                    Text(Int(store.config.smartshiftThreshold) == 255 ? "Off" : "\(Int(store.config.smartshiftThreshold))")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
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
                VStack(spacing: 12) {
                    // Top (Up)
                    VStack(spacing: 4) {
                        Label("Swipe Up", systemImage: "arrow.up")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ActionPicker(title: "", selection: $store.config.gestureUp)
                            .labelsHidden()
                            .frame(width: 170)
                    }

                    // Middle Row: Left — [Visual Pad] — Right
                    HStack(spacing: 16) {
                        VStack(spacing: 4) {
                            Label("Swipe Left", systemImage: "arrow.left")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.gestureLeft)
                                .labelsHidden()
                                .frame(width: 155)
                        }

                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                                )
                            VStack(spacing: 4) {
                                Image(systemName: "hand.point.up.left.fill")
                                    .font(.title2)
                                    .foregroundStyle(.tint)
                                Text("Hold & Drag")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 112, height: 76)

                        VStack(spacing: 4) {
                            Label("Swipe Right", systemImage: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.gestureRight)
                                .labelsHidden()
                                .frame(width: 155)
                        }
                    }

                    // Bottom (Down)
                    VStack(spacing: 4) {
                        ActionPicker(title: "", selection: $store.config.gestureDown)
                            .labelsHidden()
                            .frame(width: 170)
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
                        .frame(width: 210)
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
                HStack(alignment: .center, spacing: 20) {
                    // Left Side Thumb Buttons
                    VStack(alignment: .trailing, spacing: 16) {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("Forward Button")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.btnForward)
                                .labelsHidden()
                                .frame(width: 165)
                        }
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("Back Button")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.btnBack)
                                .labelsHidden()
                                .frame(width: 165)
                        }
                    }

                    // Center Visual Mouse Schematic
                    ZStack {
                        RoundedRectangle(cornerRadius: 42, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 42, style: .continuous)
                                    .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                            )
                        VStack(spacing: 8) {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.7))
                                .frame(width: 12, height: 28)
                            Circle()
                                .fill(Color.secondary.opacity(0.45))
                                .frame(width: 10, height: 10)
                            Spacer()
                            Text("MX")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.bottom, 14)
                        }
                        .padding(.top, 18)
                    }
                    .frame(width: 96, height: 148)

                    // Right Side: Top Wheel & Mode Shift
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Middle Click (Wheel)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.btnMiddle)
                                .labelsHidden()
                                .frame(width: 165)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Mode Shift Button")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ActionPicker(title: "", selection: $store.config.btnModeShift)
                                .labelsHidden()
                                .frame(width: 165)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 4. Keyboard Tab
struct KeyboardTabView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section("MX Keys Hardware") {
                Toggle("Use F1–F12 as Standard Function Keys (Fn Lock)", isOn: $store.config.fnLock)
                Toggle("Keyboard Backlight", isOn: $store.config.backlight)
                Stepper("Backlight Brightness: \(store.config.backlightLevel) / 7",
                        value: $store.config.backlightLevel, in: 0...7)
                    .disabled(!store.config.backlight)
                Picker("Host OS Layout", selection: $store.config.osLayout) {
                    Text("macOS (0)").tag(0)
                    Text("Windows / Linux (1)").tag(1)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 5. Tiling Tab (Snap Areas Visual + Shortcuts)
struct TilingTabView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section("Window Tiling & Drag-to-Edge Snap Areas") {
                Toggle("Enable Window Tiling Shortcuts", isOn: $store.config.tilingEnabled)
                Toggle("Enable Drag-to-Edge Snap Areas", isOn: $store.config.tilingSnapAreas)
                Stepper("Window & Edge Gap: \(store.config.tilingGap) px",
                        value: $store.config.tilingGap, in: 0...64, step: 2)
            }

            Section("Snap Zones Preview") {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                            )
                        VStack(spacing: 3) {
                            HStack(spacing: 3) {
                                snapBox("TL"); snapBox("Max"); snapBox("TR")
                            }
                            HStack(spacing: 3) {
                                snapBox("Left"); Spacer().frame(maxWidth: .infinity); snapBox("Right")
                            }
                            HStack(spacing: 3) {
                                snapBox("BL"); snapBox("Bot"); snapBox("BR")
                            }
                        }
                        .padding(6)
                    }
                    .frame(width: 210, height: 112)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Drag any window to an edge or corner")
                            .font(.subheadline.weight(.medium))
                        Text("A translucent blue preview appears before release. Works alongside keyboard shortcuts (⌃⌥←, ⌃⌥→, ⌃⌥↩).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
    }

    private func snapBox(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(Color.accentColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.accentColor.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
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

// MARK: - 7. BSP Auto-Tiling & Daemon Tab
struct BSPTabView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section("Automatic Tiling (yabai + skhd Style)") {
                Toggle("Enable Automatic BSP / Stack Tiling", isOn: $store.config.bspEnabled)
                Picker("Active Layout", selection: $store.config.bspLayout) {
                    Text("BSP Tree").tag("bsp")
                    Text("Stack").tag("stack")
                    Text("Float (Manual)").tag("float")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)

                Picker("Focus Follows Mouse", selection: $store.config.bspFFM) {
                    Text("Off").tag("off")
                    Text("Autofocus").tag("autofocus")
                    Text("Autoraise").tag("autoraise")
                }
            }

            Section("Geometry & Padding") {
                Stepper("Inner Window Gap: \(store.config.bspGap) px",
                        value: $store.config.bspGap, in: 0...64, step: 2)
                HStack {
                    Text("Default Split Ratio")
                    Spacer()
                    Slider(value: $store.config.bspSplitRatio, in: 0.15...0.85, step: 0.05)
                        .frame(width: 200)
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

            Section("Menu Bar") {
                Toggle("Show Battery & BSP Layout in macOS Menu Bar", isOn: $store.config.menubarEnabled)
            }
        }
        .formStyle(.grouped)
    }
}
