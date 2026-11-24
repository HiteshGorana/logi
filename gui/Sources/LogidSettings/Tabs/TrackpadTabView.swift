import SwiftUI

struct TrackpadTabView: View {
    @ObservedObject var store: ConfigStore

    private enum GlyphKind {
        case click(fingers: Int)
        case tap(fingers: Int)
        case swipe(fingers: Int, direction: String) // "up", "down", "left", "right"
        case tipTap(side: String) // "left", "right"
    }

    private struct GestureRowSpec: Identifiable {
        let id: String
        let title: String
        let subtitle: String?
        let glyph: GlyphKind
        let defaultAction: String
        let macOSClashHint: String?
    }

    private static let clicksTaps3: [GestureRowSpec] = [
        GestureRowSpec(id: "click_3", title: "Three-Finger Click", subtitle: nil, glyph: .click(fingers: 3), defaultAction: "middle_click", macOSClashHint: nil),
        GestureRowSpec(id: "tap_3", title: "Three-Finger Tap", subtitle: nil, glyph: .tap(fingers: 3), defaultAction: "mission_control", macOSClashHint: nil)
    ]

    private static let clicksTaps4: [GestureRowSpec] = [
        GestureRowSpec(id: "click_4", title: "Four-Finger Click", subtitle: nil, glyph: .click(fingers: 4), defaultAction: "none", macOSClashHint: nil),
        GestureRowSpec(id: "tap_4", title: "Four-Finger Tap", subtitle: nil, glyph: .tap(fingers: 4), defaultAction: "none", macOSClashHint: nil)
    ]

    private static let swipes3: [GestureRowSpec] = [
        GestureRowSpec(id: "swipe_3_up", title: "Three-Finger Swipe Up", subtitle: nil, glyph: .swipe(fingers: 3, direction: "up"), defaultAction: "none", macOSClashHint: "May clash with macOS Mission Control gesture"),
        GestureRowSpec(id: "swipe_3_down", title: "Three-Finger Swipe Down", subtitle: nil, glyph: .swipe(fingers: 3, direction: "down"), defaultAction: "none", macOSClashHint: "May clash with macOS App Exposé gesture")
    ]

    private static let swipes4: [GestureRowSpec] = [
        GestureRowSpec(id: "swipe_4_left", title: "Four-Finger Swipe Left", subtitle: nil, glyph: .swipe(fingers: 4, direction: "left"), defaultAction: "none", macOSClashHint: "May clash with macOS Spaces swipe gesture"),
        GestureRowSpec(id: "swipe_4_right", title: "Four-Finger Swipe Right", subtitle: nil, glyph: .swipe(fingers: 4, direction: "right"), defaultAction: "none", macOSClashHint: "May clash with macOS Spaces swipe gesture")
    ]

    private static let tipTaps: [GestureRowSpec] = [
        GestureRowSpec(id: "rest_1_tap_1_left", title: "Rest one finger, tap left", subtitle: "Hold one finger down, tap with a second", glyph: .tipTap(side: "left"), defaultAction: "none", macOSClashHint: nil),
        GestureRowSpec(id: "rest_1_tap_1_right", title: "Rest one finger, tap right", subtitle: "Hold one finger down, tap with a second", glyph: .tipTap(side: "right"), defaultAction: "none", macOSClashHint: nil)
    ]

    private static var allSpecs: [GestureRowSpec] {
        clicksTaps3 + clicksTaps4 + swipes3 + swipes4 + tipTaps
    }

    @State private var customShortcutRowId: String? = nil
    @State private var customShortcutInput: String = ""

    private var isEnabled: Bool { store.config.trackpadEnabled }

    private func currentAction(for key: String) -> String {
        let val = store.config.trackpadGestures[key] ?? "none"
        return val.isEmpty ? "none" : val
    }

    private func setAction(_ action: String, for key: String) {
        if action == "none" {
            store.config.trackpadGestures[key] = "none"
        } else {
            store.config.trackpadGestures[key] = action
        }
    }

    private func countAssigned(in specs: [GestureRowSpec]) -> Int {
        specs.filter { currentAction(for: $0.id) != "none" }.count
    }

    private func duplicatePeers(for spec: GestureRowSpec) -> [String] {
        let act = currentAction(for: spec.id)
        guard act != "none" else { return [] }
        return Self.allSpecs
            .filter { $0.id != spec.id && currentAction(for: $0.id) == act }
            .map { $0.title }
    }

    var body: some View {
        Form {
            // MARK: Multitouch Engine
            Section {
                Toggle(isOn: $store.config.trackpadEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Trackpad Multitouch Gestures")
                            .font(.system(size: 15, weight: .regular))
                        Text("Turn off to disable all gestures below")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("MULTITOUCH ENGINE")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                    .padding(.top, 4)
            }

            // MARK: Clicks & Taps
            Section {
                VStack(spacing: 0) {
                    ForEach(Array(Self.clicksTaps3.enumerated()), id: \.element.id) { idx, spec in
                        gestureRow(spec)
                        if idx == 0 {
                            Divider().opacity(0.45).padding(.leading, 46)
                        }
                    }

                    Divider().opacity(0.85).padding(.vertical, 9)

                    ForEach(Array(Self.clicksTaps4.enumerated()), id: \.element.id) { idx, spec in
                        gestureRow(spec)
                        if idx == 0 {
                            Divider().opacity(0.45).padding(.leading, 46)
                        }
                    }
                }
            } header: {
                sectionHeader("CLICKS & TAPS", count: countAssigned(in: Self.clicksTaps3 + Self.clicksTaps4), total: 4)
            }
            .opacity(isEnabled ? 1.0 : 0.50)
            .allowsHitTesting(isEnabled)

            // MARK: Swipes & TipTaps
            Section {
                VStack(spacing: 0) {
                    ForEach(Array(Self.swipes3.enumerated()), id: \.element.id) { idx, spec in
                        gestureRow(spec)
                        if idx == 0 {
                            Divider().opacity(0.45).padding(.leading, 46)
                        }
                    }

                    Divider().opacity(0.85).padding(.vertical, 9)

                    ForEach(Array(Self.swipes4.enumerated()), id: \.element.id) { idx, spec in
                        gestureRow(spec)
                        if idx == 0 {
                            Divider().opacity(0.45).padding(.leading, 46)
                        }
                    }

                    Divider().opacity(0.85).padding(.vertical, 9)

                    ForEach(Array(Self.tipTaps.enumerated()), id: \.element.id) { idx, spec in
                        gestureRow(spec)
                        if idx == 0 {
                            Divider().opacity(0.45).padding(.leading, 46)
                        }
                    }
                }
            } header: {
                sectionHeader("SWIPES & TIPTAPS", count: countAssigned(in: Self.swipes3 + Self.swipes4 + Self.tipTaps), total: 6)
            }
            .opacity(isEnabled ? 1.0 : 0.50)
            .allowsHitTesting(isEnabled)
            // MARK: Gesture Tester
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "hand.point.up.left.and.text")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gesture Tester")
                            .font(.system(size: 15, weight: .regular))
                        Text("Perform any 3- or 4-finger gesture on your trackpad while the daemon is active to test bindings.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(store.live.daemonRunning ? "Live" : "Daemon off")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(store.live.daemonRunning ? Color.green : Color.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((store.live.daemonRunning ? Color.green : Color.secondary).opacity(0.12), in: Capsule())
                }
                .padding(.vertical, 2)
            }
            .opacity(isEnabled ? 1.0 : 0.50)
        }
        .formStyle(.grouped)
        .focusable(false)
    }

    // MARK: - Subviews

    private func sectionHeader(_ title: String, count: Int, total: Int) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
            Spacer()
            Text("\(count) of \(total) set")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .textCase(nil)
        }
    }

    private func gestureRow(_ spec: GestureRowSpec) -> some View {
        let action = currentAction(for: spec.id)
        let isChanged = action != spec.defaultAction
        let dupes = duplicatePeers(for: spec)
        let clashHint = (action != "none") ? spec.macOSClashHint : nil

        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 12) {
                trackpadGlyph(spec.glyph, isAssigned: action != "none")
                    .frame(width: 34, height: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(spec.title)
                            .font(.system(size: 15, weight: .regular))
                        if isChanged {
                            Button("Reset") {
                                withAnimation(.easeInOut(duration: 0.14)) {
                                    setAction(spec.defaultAction, for: spec.id)
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                        }
                    }
                    if let subtitle = spec.subtitle {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                actionPillMenu(for: spec, current: action)
            }
            .frame(minHeight: 34)

            if !dupes.isEmpty || clashHint != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if !dupes.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10.5))
                            Text("Duplicate assignment with \(dupes.joined(separator: ", "))")
                                .font(.system(size: 11.5))
                        }
                        .foregroundStyle(.orange)
                    }
                    if let hint = clashHint {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10.5))
                            Text(hint)
                                .font(.system(size: 11.5))
                        }
                        .foregroundStyle(.orange)
                    }
                }
                .padding(.leading, 46)
            }
        }
        .padding(.vertical, 6)
    }

    private func actionPillMenu(for spec: GestureRowSpec, current: String) -> some View {
        let isNone = (current == "none")
        let label = Self.labelForAction(current)
        let icon = Self.iconForAction(current)

        return HStack(spacing: 6) {
            if !isNone {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
            }
            Text(label)
                .font(.system(size: 12.5, weight: isNone ? .regular : .medium))
                .foregroundStyle(isNone ? Color(nsColor: .tertiaryLabelColor) : .primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(isNone ? Color.secondary.opacity(0.45) : Color.secondary.opacity(0.75))
        }
        .padding(.horizontal, 10)
        .frame(width: 200, height: 28)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isNone ? Color.clear : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(isNone ? Color.clear : Color.secondary.opacity(0.28), lineWidth: 1)
        )
        .overlay(
            Menu {
                Section("Mouse") {
                    menuButton("middle_click", for: spec.id)
                    menuButton("browser_back", for: spec.id)
                    menuButton("browser_forward", for: spec.id)
                    menuButton("smartshift_toggle", for: spec.id)
                }
                Section("System") {
                    menuButton("launchpad", for: spec.id)
                    menuButton("volume_up", for: spec.id)
                    menuButton("volume_down", for: spec.id)
                    menuButton("volume_mute", for: spec.id)
                    menuButton("media_play", for: spec.id)
                    menuButton("media_next", for: spec.id)
                    menuButton("media_prev", for: spec.id)
                    menuButton("copy", for: spec.id)
                    menuButton("paste", for: spec.id)
                }
                Section("Window") {
                    menuButton("mission_control", for: spec.id)
                    menuButton("app_expose", for: spec.id)
                    menuButton("space_left", for: spec.id)
                    menuButton("space_right", for: spec.id)
                    menuButton("space_next_loop", for: spec.id)
                }
                Divider()
                Button("Custom shortcut…") {
                    customShortcutInput = isNone || ActionCatalog.all.contains(where: { $0.id == current }) ? "" : current
                    customShortcutRowId = spec.id
                }
                Divider()
                Button("None") {
                    setAction("none", for: spec.id)
                }
            } label: {
                Color.clear
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        )
        .popover(isPresented: Binding(
            get: { customShortcutRowId == spec.id },
            set: { if !$0 { customShortcutRowId = nil } }
        ), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Custom Shortcut")
                    .font(.system(size: 13, weight: .semibold))
                Text("Enter a key combo (e.g. cmd+w, ctrl+tab)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    TextField("cmd+w", text: $customShortcutInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            applyCustomShortcut(for: spec.id)
                        }
                    Button("Set") {
                        applyCustomShortcut(for: spec.id)
                    }
                    .disabled(customShortcutInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(12)
            .frame(width: 240)
        }
    }

    private func menuButton(_ actionId: String, for gestureId: String) -> some View {
        Button {
            setAction(actionId, for: gestureId)
        } label: {
            Label(Self.labelForAction(actionId), systemImage: Self.iconForAction(actionId))
        }
    }

    private func applyCustomShortcut(for gestureId: String) {
        let trimmed = customShortcutInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        setAction(trimmed, for: gestureId)
        customShortcutRowId = nil
    }

    // MARK: - Trackpad Outline Glyphs

    private func trackpadGlyph(_ kind: GlyphKind, isAssigned: Bool) -> some View {
        let accent: Color = isAssigned ? .accentColor : .secondary
        return ZStack {
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .stroke(isAssigned ? Color.accentColor.opacity(0.45) : Color.secondary.opacity(0.32), lineWidth: 1)
                )

            switch kind {
            case .click(let fingers):
                HStack(spacing: fingers >= 4 ? 2.5 : 3.5) {
                    ForEach(0..<fingers, id: \.self) { _ in
                        Circle()
                            .stroke(accent, lineWidth: 1.3)
                            .frame(width: 4.5, height: 4.5)
                    }
                }
            case .tap(let fingers):
                HStack(spacing: fingers >= 4 ? 2.5 : 3.5) {
                    ForEach(0..<fingers, id: \.self) { _ in
                        Circle()
                            .fill(accent)
                            .frame(width: 4.2, height: 4.2)
                    }
                }
            case .swipe(let fingers, let direction):
                VStack(spacing: 2) {
                    if direction == "up" {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(accent)
                    } else if direction == "left" {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(accent)
                    } else if direction == "right" {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(accent)
                    }

                    HStack(spacing: 2.2) {
                        ForEach(0..<fingers, id: \.self) { _ in
                            Circle()
                                .fill(accent)
                                .frame(width: 3.4, height: 3.4)
                        }
                    }

                    if direction == "down" {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(accent)
                    }
                }
            case .tipTap(let side):
                HStack(spacing: 6) {
                    if side == "left" {
                        Circle()
                            .fill(accent)
                            .frame(width: 5.5, height: 5.5)
                        Circle()
                            .stroke(accent.opacity(0.85), lineWidth: 1.5)
                            .frame(width: 7.5, height: 7.5)
                    } else {
                        Circle()
                            .stroke(accent.opacity(0.85), lineWidth: 1.5)
                            .frame(width: 7.5, height: 7.5)
                        Circle()
                            .fill(accent)
                            .frame(width: 5.5, height: 5.5)
                    }
                }
            }
        }
    }

    // MARK: - Action Metadata

    private static func labelForAction(_ id: String) -> String {
        if let found = ActionCatalog.all.first(where: { $0.id == id }) {
            return found.label
        }
        return id
    }

    private static func iconForAction(_ id: String) -> String {
        switch id {
        case "middle_click": return "computermouse"
        case "browser_back": return "chevron.left"
        case "browser_forward": return "chevron.right"
        case "smartshift_toggle": return "dial.medium"
        case "launchpad": return "square.grid.3x3"
        case "mission_control": return "rectangle.3.group"
        case "app_expose": return "macwindow.on.rectangle"
        case "space_left": return "arrow.left.square"
        case "space_right": return "arrow.right.square"
        case "space_next_loop": return "arrow.triangle.2.circlepath"
        case "volume_up": return "speaker.wave.3"
        case "volume_down": return "speaker.wave.1"
        case "volume_mute": return "speaker.slash"
        case "media_play": return "playpause"
        case "media_next": return "forward.end"
        case "media_prev": return "backward.end"
        case "copy": return "doc.on.doc"
        case "paste": return "doc.on.clipboard"
        default: return "command"
        }
    }
}

