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

struct BatteryStatusBadge: View {
    let level: Int?
    let charging: Bool

    var body: some View {
        if let bat = level {
            let hasReading = bat > 0
            let isCritical = !charging && hasReading && bat < 10
            let isLow = !charging && hasReading && bat < 20
            let tintColor: Color = charging ? .green : (isCritical ? .red : (isLow ? .orange : .secondary))
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: charging ? "battery.100.bolt" : (isCritical ? "battery.0" : (isLow ? "battery.25" : "battery.75")))
                    .font(.callout)
                if charging {
                    Text(hasReading ? "\(bat)% · Charging" : "Charging")
                        .font(.callout.monospacedDigit())
                } else if hasReading {
                    Text("\(bat)%")
                        .font(.callout.monospacedDigit())
                    if isLow {
                        Text("· Low battery")
                            .font(.caption.weight(.medium))
                    }
                } else {
                    Text("—")
                        .font(.callout)
                }
            }
            .foregroundStyle(tintColor)
        }
    }
}

struct DeviceHeaderCard: View {
    let symbol: String
    let tint: Color
    let name: String
    let transport: String
    let connected: Bool
    let battery: Int?
    let charging: Bool
    var checking: Bool = false
    var onRescan: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            SettingsIconBadge(symbol: symbol, color: connected ? tint : .gray)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(checking && !connected ? "Checking device…" : name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(connected ? .primary : .secondary)
                    HStack(spacing: 4) {
                        if checking && !connected {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.65)
                            Text("Checking…")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        } else {
                            Circle()
                                .fill(connected ? Color.green : Color.secondary.opacity(0.45))
                                .frame(width: 6, height: 6)
                            Text(connected ? (transport.isEmpty ? "Connected" : "Connected · \(transport)") : "Disconnected")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(connected ? .primary : .secondary)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                }
                Text("HID++ 2.0")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            BatteryStatusBadge(level: battery, charging: charging)
            if let onRescan {
                Button {
                    onRescan()
                } label: {
                    HStack(spacing: 4) {
                        if checking {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.7)
                        }
                        Text("Rescan")
                    }
                }
                .controlSize(.small)
                .disabled(checking)
            }
        }
        .padding(.vertical, 2)
    }
}

struct SharedSliderRow: View {
    let title: String
    let subtitle: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    let minLabel: String
    let maxLabel: String
    let unit: String
    let defaultValue: Double
    let format: (Double) -> String
    let parse: (String) -> Double?

    @State private var textValue: String = ""
    @FocusState private var isFocused: Bool

    private var isModified: Bool { abs(value - defaultValue) > 0.001 }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 15, weight: .regular))
                    if isModified {
                        Button("Reset") {
                            value = defaultValue
                            textValue = format(defaultValue)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                    }
                }
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            HStack(spacing: 10) {
                VStack(spacing: 2) {
                    Slider(value: $value, in: range)
                        .tint(.accentColor)
                        .frame(minWidth: 160, maxWidth: 180)
                    HStack {
                        Text(minLabel)
                        Spacer()
                        Text(maxLabel)
                    }
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 160, maxWidth: 180)
                }
                HStack(spacing: 4) {
                    TextField("", text: $textValue)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .focused($isFocused)
                        .onSubmit { commit() }
                        .onExitCommand {
                            textValue = format(value)
                            isFocused = false
                        }
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(width: unit.isEmpty ? 54 : 80)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(isFocused ? Color.accentColor : Color.secondary.opacity(0.28), lineWidth: 1))
            }
        }
        .onAppear { textValue = format(value) }
        .onChange(of: value) { v in if !isFocused { textValue = format(v) } }
        .onChange(of: isFocused) { focused in if !focused { commit() } }
    }

    private func commit() {
        if let parsed = parse(textValue.trimmingCharacters(in: .whitespaces)) {
            let clamped = min(max(parsed, range.lowerBound), range.upperBound)
            value = clamped
            textValue = format(clamped)
        } else {
            textValue = format(value)
        }
    }
}

