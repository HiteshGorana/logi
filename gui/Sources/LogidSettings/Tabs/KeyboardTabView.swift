import SwiftUI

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

