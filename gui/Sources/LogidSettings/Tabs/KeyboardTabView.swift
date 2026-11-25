import SwiftUI

struct MXKeySpec: Identifiable {
    let id: String          // config key in [mx_keys_remap]
    let shortLabel: String  // compact keycap label
    let title: String       // full UI name
    let defaultAction: String
    let defaultSymbol: String
    let isNumpad: Bool
}

private let mxKeysTopRow: [MXKeySpec] = [
    MXKeySpec(id: "brightness_down", shortLabel: "F1",  title: "Brightness Down Key", defaultAction: "Brightness Down", defaultSymbol: "sun.min", isNumpad: false),
    MXKeySpec(id: "brightness_up",   shortLabel: "F2",  title: "Brightness Up Key",   defaultAction: "Brightness Up",   defaultSymbol: "sun.max", isNumpad: false),
    MXKeySpec(id: "backlight_down",  shortLabel: "F3",  title: "Backlight Down Key",  defaultAction: "Backlight Down",  defaultSymbol: "light.min", isNumpad: false),
    MXKeySpec(id: "backlight_up",    shortLabel: "F4",  title: "Backlight Up Key",    defaultAction: "Backlight Up",    defaultSymbol: "light.max", isNumpad: false),
    MXKeySpec(id: "dictation",       shortLabel: "F5",  title: "Dictation Key",       defaultAction: "Dictation",       defaultSymbol: "mic", isNumpad: false),
    MXKeySpec(id: "emoji",           shortLabel: "F6",  title: "Emoji Key",           defaultAction: "Emoji Picker",    defaultSymbol: "face.smiling", isNumpad: false),
    MXKeySpec(id: "mic_mute",        shortLabel: "F7",  title: "Mic Mute Key",        defaultAction: "Mute Microphone", defaultSymbol: "mic.slash", isNumpad: false),
    MXKeySpec(id: "prev_track",      shortLabel: "F8",  title: "Previous Track Key",  defaultAction: "Previous Track",  defaultSymbol: "backward.end", isNumpad: false),
    MXKeySpec(id: "play_pause",      shortLabel: "F9",  title: "Play/Pause Key",      defaultAction: "Play / Pause",    defaultSymbol: "playpause", isNumpad: false),
    MXKeySpec(id: "next_track",      shortLabel: "F10", title: "Next Track Key",      defaultAction: "Next Track",      defaultSymbol: "forward.end", isNumpad: false),
    MXKeySpec(id: "mute",            shortLabel: "F11", title: "Mute Key",            defaultAction: "Mute Audio",      defaultSymbol: "speaker.slash", isNumpad: false),
    MXKeySpec(id: "volume_down",     shortLabel: "F12", title: "Volume Down Key",     defaultAction: "Volume Down",     defaultSymbol: "speaker.wave.1", isNumpad: false),
    MXKeySpec(id: "volume_up",       shortLabel: "Vol+",title: "Volume Up Key",       defaultAction: "Volume Up",       defaultSymbol: "speaker.wave.3", isNumpad: false),
    MXKeySpec(id: "calculator",      shortLabel: "Calc",title: "Calculator Key",      defaultAction: "Calculator",      defaultSymbol: "plus.forwardslash.minus", isNumpad: true),
    MXKeySpec(id: "screen_capture",  shortLabel: "Cap", title: "Screen Capture Key",  defaultAction: "Screen Capture",  defaultSymbol: "camera.viewfinder", isNumpad: true),
    MXKeySpec(id: "look_up",         shortLabel: "Find",title: "Look Up Key",         defaultAction: "Look Up",         defaultSymbol: "magnifyingglass", isNumpad: true),
    MXKeySpec(id: "lock",            shortLabel: "Lock",title: "Lock Key",            defaultAction: "Lock Screen",     defaultSymbol: "lock", isNumpad: true),
]

struct KeyboardTabView: View {
    @ObservedObject var store: ConfigStore
    @State private var selectedKeyID: String = "mic_mute"
    @State private var hoveredMenu: Bool = false
    @State private var isRecordingShortcut: Bool = false
    @State private var shortcutMonitor: Any? = nil
    @FocusState private var keyMapFocused: Bool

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
        if val.hasPrefix("exec:") { return "exec" }
        if val.hasPrefix("shortcut:") { return "shortcut" }
        return val
    }

    private func actionSymbol(for mode: String) -> String {
        switch mode {
        case "native": return "keyboard"
        case "exec": return "terminal"
        case "shortcut": return "command"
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
        case "shortcut":
            let raw = store.config.mxKeysRemap[keyID] ?? ""
            let spec = raw.hasPrefix("shortcut:") ? String(raw.dropFirst(9)) : raw
            return spec.isEmpty ? "Keyboard Shortcut" : spec
        default: return ActionCatalog.all.first(where: { $0.id == mode })?.label ?? mode
        }
    }

    private func keyCap(_ key: MXKeySpec) -> some View {
        let isSelected = selectedKeyID == key.id
        let mode = actionMode(for: key.id)
        let isCustomized = mode != "native"
        let capSymbol = isCustomized ? actionSymbol(for: mode) : key.defaultSymbol
        return Button {
            keyMapFocused = true
            withAnimation(.easeInOut(duration: 0.12)) {
                selectedKeyID = key.id
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 1.5) {
                    Image(systemName: capSymbol)
                        .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .white : (isCustomized ? Color.accentColor : .primary))
                    Text(key.shortLabel)
                        .font(.system(size: 6.5, weight: isSelected ? .bold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                        .lineLimit(1)
                }
                .frame(width: 28, height: 30)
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
                        .frame(width: 4.5, height: 4.5)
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
            .frame(width: width, height: 30)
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

    private func moveSelection(by delta: Int) {
        guard let idx = mxKeysTopRow.firstIndex(where: { $0.id == selectedKeyID }) else { return }
        let next = (idx + delta + mxKeysTopRow.count) % mxKeysTopRow.count
        withAnimation(.easeInOut(duration: 0.12)) {
            selectedKeyID = mxKeysTopRow[next].id
        }
    }

    private var customizedKeys: [MXKeySpec] {
        mxKeysTopRow.filter { actionMode(for: $0.id) != "native" }
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
        Form {
            // MARK: Connected Keyboard
            Section {
                DeviceHeaderCard(
                    symbol: "keyboard.fill",
                    tint: .blue,
                    name: store.live.keyboardName,
                    transport: store.live.keyboardTransport,
                    connected: isConnected,
                    battery: store.live.keyboardBattery,
                    charging: store.live.keyboardCharging,
                    checking: store.isProbingDevices,
                    onRescan: { store.refreshLive() }
                )
            } header: {
                Text("CONNECTED KEYBOARD")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .onAppear {
                store.refreshLive()
            }

            // MARK: Top-Row Keys
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    // MX Keys Top-Row Key Map
                    HStack(spacing: 2.5) {
                        staticKeyCap("Esc", width: 22, tooltip: "Not programmable")
                        ForEach(mxKeysTopRow.filter { !$0.isNumpad }) { key in
                            keyCap(key)
                        }
                        Spacer().frame(width: 4)
                        HStack(spacing: 2) {
                            staticKeyCap("1", width: 15, tooltip: "Not programmable")
                            staticKeyCap("2", width: 15, tooltip: "Not programmable")
                            staticKeyCap("3", width: 15, tooltip: "Not programmable")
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
                            .stroke(keyMapFocused ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.09), lineWidth: keyMapFocused ? 1.5 : 0.75)
                    )
                    .focusable()
                    .focused($keyMapFocused)
                    .onMoveCommand { direction in
                        switch direction {
                        case .left: moveSelection(by: -1)
                        case .right: moveSelection(by: 1)
                        default: break
                        }
                    }

                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 5, height: 5)
                            Text("customized")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("Use ← / → to navigate keys")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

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
                                } else if newMode == "shortcut" {
                                    let cur = store.config.mxKeysRemap[sel.id] ?? ""
                                    if !cur.hasPrefix("shortcut:") {
                                        store.config.mxKeysRemap[sel.id] = "shortcut:cmd+shift+4"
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
                                                _ = store.config.mxKeysRemap.removeValue(forKey: sel.id)
                                            }
                                        }
                                        .buttonStyle(.link)
                                        .font(.system(size: 12))
                                    }
                                }
                                Text("Default: \(sel.defaultAction) · \(sel.shortLabel)")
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
                        } else if mode == "shortcut" {
                            let scBinding = Binding<String>(
                                get: {
                                    let v = store.config.mxKeysRemap[sel.id] ?? ""
                                    return v.hasPrefix("shortcut:") ? String(v.dropFirst(9)) : v
                                },
                                set: { store.config.mxKeysRemap[sel.id] = "shortcut:\($0)" }
                            )
                            HStack(spacing: 8) {
                                Image(systemName: "command")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("Shortcut (e.g. cmd+shift+4)", text: scBinding)
                                    .font(.system(.caption, design: .monospaced))
                                    .textFieldStyle(.roundedBorder)
                                Button(isRecordingShortcut ? "Press keys… (Esc)" : "Record") {
                                    if isRecordingShortcut {
                                        stopRecordingShortcut()
                                    } else {
                                        startRecordingShortcut(for: sel.id)
                                    }
                                }
                                .controlSize(.small)
                                .buttonStyle(.bordered)
                                .tint(isRecordingShortcut ? .red : .accentColor)
                            }
                            .onDisappear { stopRecordingShortcut() }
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
                                        withAnimation(.easeInOut(duration: 0.12)) {
                                            selectedKeyID = key.id
                                        }
                                    } label: {
                                        Text("\(key.shortLabel) → \(actionSummary(for: key.id))")
                                            .font(.caption2)
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Select \(key.title) (\(actionSummary(for: key.id)))")

                                    Button {
                                        withAnimation(.easeInOut(duration: 0.14)) {
                                            _ = store.config.mxKeysRemap.removeValue(forKey: key.id)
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
                            Spacer()
                            if customizedKeys.count >= 2 {
                                Button("Reset all") {
                                    withAnimation(.easeInOut(duration: 0.14)) {
                                        store.config.mxKeysRemap.removeAll()
                                    }
                                }
                                .buttonStyle(.link)
                                .font(.caption2)
                            }
                        }
                        .id("customized-chips")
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
                        Button("\(customizedKeys.count) customized") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                scrollProxy.scrollTo("customized-chips", anchor: .center)
                            }
                        }
                        .buttonStyle(.plain)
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
                        VStack(spacing: 3) {
                            Slider(
                                value: Binding(
                                    get: { Double(store.config.backlightLevel) },
                                    set: { store.config.backlightLevel = Int($0.rounded()) }
                                ),
                                in: 0...7,
                                step: 1
                            )
                            HStack(spacing: 0) {
                                ForEach(0...7, id: \.self) { tick in
                                    Rectangle()
                                        .fill(Color.secondary.opacity(tick == store.config.backlightLevel ? 0.85 : 0.35))
                                        .frame(width: 1, height: tick == 0 || tick == 7 ? 5 : 3.5)
                                    if tick < 7 { Spacer(minLength: 0) }
                                }
                            }
                            .padding(.horizontal, 7)
                            HStack {
                                Text("Min (0)")
                                Spacer()
                                Text("Max (7)")
                            }
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .frame(width: 210)

                        Stepper(value: $store.config.backlightLevel, in: 0...7) {
                            Text("\(store.config.backlightLevel) / 7")
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.primary)
                                .frame(width: 38, alignment: .trailing)
                        }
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
            } header: {
                Text("FUNCTION KEYS")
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
                    selection.wrappedValue = "shortcut"
                } label: {
                    if mode == "shortcut" { Label("Keyboard Shortcut…", systemImage: "checkmark") }
                    else { Text("Keyboard Shortcut…") }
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

    private func stopRecordingShortcut() {
        if let m = shortcutMonitor {
            NSEvent.removeMonitor(m)
            shortcutMonitor = nil
        }
        isRecordingShortcut = false
    }

    private func startRecordingShortcut(for keyID: String) {
        stopRecordingShortcut()
        isRecordingShortcut = true
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels
                stopRecordingShortcut()
                return nil
            }
            var parts: [String] = []
            let flags = event.modifierFlags
            if flags.contains(.control) { parts.append("ctrl") }
            if flags.contains(.option)  { parts.append("opt") }
            if flags.contains(.command) { parts.append("cmd") }
            if flags.contains(.shift)   { parts.append("shift") }

            let keyName: String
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
                let ch = (event.charactersIgnoringModifiers ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !ch.isEmpty else { return nil }
                keyName = ch
            }
            parts.append(keyName)
            store.config.mxKeysRemap[keyID] = "shortcut:\(parts.joined(separator: "+"))"
            stopRecordingShortcut()
            return nil
        }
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

