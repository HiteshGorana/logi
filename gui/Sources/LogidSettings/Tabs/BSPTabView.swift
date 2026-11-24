import SwiftUI

struct BSPTabView: View {
    @ObservedObject var store: ConfigStore

    private enum FocusField: Hashable {
        case gap
        case splitRatio
        case padTop
        case padBottom
        case padLeft
        case padRight
        case customApp
    }

    private enum PadEdge: CaseIterable {
        case top, bottom, left, right
    }

    private static let defaultGap = 8
    private static let defaultSplitRatio = 0.50
    private static let defaultPad = 8
    private static let defaultFloatApps = "System Settings,System Preferences,Calculator,Archive Utility,Activity Monitor"

    private static let commonApps: [String] = [
        "System Settings", "Calculator", "Activity Monitor", "Archive Utility",
        "Finder", "Preview", "Notes", "Messages", "FaceTime", "Music",
        "App Store", "Disk Utility", "Font Book", "QuickTime Player", "1Password"
    ]

    @FocusState private var focusedField: FocusField?
    @State private var gapText: String = ""
    @State private var ratioText: String = ""
    @State private var topPadText: String = ""
    @State private var bottomPadText: String = ""
    @State private var leftPadText: String = ""
    @State private var rightPadText: String = ""
    @State private var linkAllPadding: Bool = true
    @State private var showAddAppPopover: Bool = false
    @State private var customAppText: String = ""

    private var isEnabled: Bool { store.config.bspEnabled }

    private var floatAppList: [String] {
        store.config.bspFloatApps
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var isPaddingModified: Bool {
        store.config.bspTopPad != Self.defaultPad ||
        store.config.bspBottomPad != Self.defaultPad ||
        store.config.bspLeftPad != Self.defaultPad ||
        store.config.bspRightPad != Self.defaultPad
    }

    private var activePadEdge: PadEdge? {
        switch focusedField {
        case .padTop: return .top
        case .padBottom: return .bottom
        case .padLeft: return .left
        case .padRight: return .right
        default: return nil
        }
    }

    private var layoutDescription: String {
        switch store.config.bspLayout {
        case "stack": return "Layers all windows in one frame; cycle through them with hotkeys."
        case "float": return "Leaves windows free-floating while keeping BSP hotkeys active."
        default:      return "Splits each new window into alternating binary panes automatically."
        }
    }

    private var ffmTitle: String {
        switch store.config.bspFFM {
        case "autofocus": return "Autofocus"
        case "autoraise": return "Autoraise"
        default:          return "Off"
        }
    }

    var body: some View {
        Form {
            // MARK: Automatic Tiling
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(isOn: $store.config.bspEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Enable Automatic BSP / Stack Tiling")
                                .font(.system(size: 15, weight: .regular))
                            Text("Automatically arrange windows as they open, close, or resize")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 16) {
                        layoutPreview
                            .frame(width: 126, height: 78)

                        VStack(alignment: .leading, spacing: 8) {
                            layoutSegmentedControl
                            Text(layoutDescription)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .opacity(isEnabled ? 1.0 : 0.60)
                .allowsHitTesting(isEnabled)

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Focus Follows Mouse")
                            .font(.system(size: 15, weight: .regular))
                        Text("Move keyboard focus to the window under the cursor")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ffmDropdown
                }
                .opacity(isEnabled ? 1.0 : 0.60)
                .allowsHitTesting(isEnabled)
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("AUTOMATIC TILING")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .tracking(0.6)
                    Text("yabai + skhd style automatic window management")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                }
                .padding(.bottom, 2)
            }

            // MARK: Geometry & Padding
            Section {
                // Inner window gap
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text("Inner window gap")
                                .font(.system(size: 15, weight: .regular))
                            if store.config.bspGap != Self.defaultGap {
                                resetLink {
                                    store.config.bspGap = Self.defaultGap
                                    gapText = "\(Self.defaultGap)"
                                }
                            }
                        }
                        Text("Space between adjacent tiled windows (0–64 px)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    pxNumberField(text: $gapText, field: .gap, onCommit: commitGap, onCancel: syncTextsFromConfig)
                        .frame(width: 82)
                }

                // Split ratio
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text("Default split ratio")
                                    .font(.system(size: 15, weight: .regular))
                                if abs(store.config.bspSplitRatio - Self.defaultSplitRatio) > 0.001 {
                                    resetLink {
                                        store.config.bspSplitRatio = Self.defaultSplitRatio
                                        ratioText = String(format: "%.2f", Self.defaultSplitRatio)
                                    }
                                }
                            }
                            Text("Initial proportion given to the primary pane on split")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 10) {
                            VStack(spacing: 2) {
                                Slider(
                                    value: Binding(
                                        get: { min(max(store.config.bspSplitRatio, 0.1), 0.9) },
                                        set: { v in
                                            let rounded = (v * 20).rounded() / 20
                                            store.config.bspSplitRatio = rounded
                                            ratioText = String(format: "%.2f", rounded)
                                        }
                                    ),
                                    in: 0.1...0.9
                                )
                                .tint(.accentColor)
                                .frame(width: 170)

                                HStack {
                                    Text("0.1")
                                    Spacer()
                                    Text("0.9")
                                }
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 170)
                            }

                            TextField("", text: $ratioText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .multilineTextAlignment(.trailing)
                                .focused($focusedField, equals: .splitRatio)
                                .onSubmit { commitRatio() }
                                .onExitCommand {
                                    syncTextsFromConfig()
                                    focusedField = nil
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .frame(width: 54)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(focusedField == .splitRatio ? Color.accentColor : Color.secondary.opacity(0.28), lineWidth: 1)
                                )
                        }
                    }
                }

                // Screen padding
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text("Screen padding")
                                    .font(.system(size: 15, weight: .regular))
                                if isPaddingModified {
                                    resetLink {
                                        store.config.bspTopPad = Self.defaultPad
                                        store.config.bspBottomPad = Self.defaultPad
                                        store.config.bspLeftPad = Self.defaultPad
                                        store.config.bspRightPad = Self.defaultPad
                                        syncTextsFromConfig()
                                    }
                                }
                            }
                            Text("Outer margin around tiled windows on each screen edge")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            linkAllPadding.toggle()
                            if linkAllPadding {
                                let v = store.config.bspTopPad
                                store.config.bspBottomPad = v
                                store.config.bspLeftPad = v
                                store.config.bspRightPad = v
                                syncTextsFromConfig()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: linkAllPadding ? "link" : "link.badge.plus")
                                    .font(.system(size: 11, weight: .medium))
                                Text("Link all")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(linkAllPadding ? Color.accentColor : .secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(linkAllPadding ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
                            )
                            .overlay(
                                Capsule()
                                    .stroke(linkAllPadding ? Color.accentColor.opacity(0.45) : Color.secondary.opacity(0.25), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(alignment: .center, spacing: 16) {
                        paddingEdgeGlyph
                            .frame(width: 58, height: 48)

                        VStack(spacing: 8) {
                            HStack(spacing: 12) {
                                padFieldRow(label: "Top", text: $topPadText, field: .padTop, edge: .top)
                                padFieldRow(label: "Bottom", text: $bottomPadText, field: .padBottom, edge: .bottom)
                            }
                            HStack(spacing: 12) {
                                padFieldRow(label: "Left", text: $leftPadText, field: .padLeft, edge: .left)
                                padFieldRow(label: "Right", text: $rightPadText, field: .padRight, edge: .right)
                            }
                        }
                    }
                }

                // Auto-Float Apps
                autoFloatAppsRow
            } header: {
                Text("GEOMETRY & PADDING")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
            }
            .opacity(isEnabled ? 1.0 : 0.60)
            .allowsHitTesting(isEnabled)

            // MARK: Menu Bar & Hotkeys
            Section {
                Toggle(isOn: $store.config.menubarEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show in menu bar")
                            .font(.system(size: 15, weight: .regular))
                        Text("Display battery level and active BSP layout in the macOS menu bar")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 14) {
                        hotkeyGroup(title: "Focus", keys: ["⌥", "H", "J", "K", "L"])
                        hotkeyGroup(title: "Swap", keys: ["⌥", "⇧", "H", "J", "K", "L"])
                    }
                    HStack(alignment: .top, spacing: 14) {
                        hotkeyGroup(title: "Rotate", keys: ["⌥", "R"])
                        hotkeyGroup(title: "Float", keys: ["⌥", "T"])
                        hotkeyGroup(title: "Layout", keys: ["⌥", "M"])
                    }
                }
                .padding(.vertical, 2)
                .opacity(isEnabled ? 1.0 : 0.45)
            } header: {
                Text("MENU BAR & HOTKEYS")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
            }
        }
        .formStyle(.grouped)
        .focusable(false)
        .onAppear {
            syncTextsFromConfig()
            linkAllPadding = (
                store.config.bspTopPad == store.config.bspBottomPad &&
                store.config.bspTopPad == store.config.bspLeftPad &&
                store.config.bspTopPad == store.config.bspRightPad
            )
            focusedField = nil
        }
        .onChange(of: focusedField) { oldField in
            // Commit any edited field on focus loss
            commitAllEditedFields()
            _ = oldField
        }
        .onChange(of: store.config.bspGap) { _ in
            if focusedField != .gap { gapText = "\(store.config.bspGap)" }
        }
        .onChange(of: store.config.bspSplitRatio) { _ in
            if focusedField != .splitRatio { ratioText = String(format: "%.2f", store.config.bspSplitRatio) }
        }
        .onChange(of: store.config.bspTopPad) { _ in
            if focusedField != .padTop { topPadText = "\(store.config.bspTopPad)" }
        }
        .onChange(of: store.config.bspBottomPad) { _ in
            if focusedField != .padBottom { bottomPadText = "\(store.config.bspBottomPad)" }
        }
        .onChange(of: store.config.bspLeftPad) { _ in
            if focusedField != .padLeft { leftPadText = "\(store.config.bspLeftPad)" }
        }
        .onChange(of: store.config.bspRightPad) { _ in
            if focusedField != .padRight { rightPadText = "\(store.config.bspRightPad)" }
        }
    }

    // MARK: - Subviews

    private var autoFloatAppsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("Auto-Float Apps")
                            .font(.system(size: 15, weight: .regular))
                        if store.config.bspFloatApps != Self.defaultFloatApps {
                            resetLink {
                                store.config.bspFloatApps = Self.defaultFloatApps
                            }
                        }
                    }
                    Text("Applications that always float instead of joining the tiling layout")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    customAppText = ""
                    showAddAppPopover.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Add app…")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                    .overlay(
                        Capsule()
                            .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showAddAppPopover, arrowEdge: .bottom) {
                    addAppPopoverContent
                }
            }

            if floatAppList.isEmpty {
                Text("No apps excluded — all standard windows will tile.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                BSPFlowLayout(spacing: 6) {
                    ForEach(floatAppList, id: \.self) { app in
                        HStack(spacing: 5) {
                            Text(app)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary)
                            Button {
                                removeFloatApp(app)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Remove \(app)")
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            Capsule()
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private var layoutSegmentedControl: some View {
        let items: [(id: String, title: String, icon: String)] = [
            ("bsp", "BSP", "rectangle.split.2x1"),
            ("stack", "Stack", "square.stack.3d.up"),
            ("float", "Float", "macwindow.on.rectangle")
        ]
        return HStack(spacing: 3) {
            ForEach(items, id: \.id) { item in
                let selected = store.config.bspLayout == item.id
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        store.config.bspLayout = item.id
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.icon)
                            .font(.system(size: 11.5, weight: .medium))
                        Text(item.title)
                            .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(selected ? Color.accentColor : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.secondary.opacity(0.22), lineWidth: 1)
        )
    }

    private var ffmDropdown: some View {
        HStack(spacing: 6) {
            Text(ffmTitle)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .frame(width: 148)
        .background(
            Capsule()
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            Capsule()
                .stroke(Color.secondary.opacity(0.26), lineWidth: 1)
        )
        .overlay(
            Menu {
                Button("Off") { store.config.bspFFM = "off" }
                Button("Autofocus") { store.config.bspFFM = "autofocus" }
                Button("Autoraise") { store.config.bspFFM = "autoraise" }
            } label: {
                Color.clear
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        )
    }

    private func resetLink(action: @escaping () -> Void) -> some View {
        Button("Reset") {
            withAnimation(.easeInOut(duration: 0.14)) {
                action()
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(Color.accentColor)
    }

    private func pxNumberField(
        text: Binding<String>,
        field: FocusField,
        onCommit: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 4) {
            TextField("", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .multilineTextAlignment(.trailing)
                .focused($focusedField, equals: field)
                .onSubmit {
                    onCommit()
                    focusedField = nil
                }
                .onExitCommand {
                    onCancel()
                    focusedField = nil
                }
            Text("px")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(focusedField == field ? Color.accentColor : Color.secondary.opacity(0.28), lineWidth: 1)
        )
    }

    private func padFieldRow(label: String, text: Binding<String>, field: FocusField, edge: PadEdge) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
            pxNumberField(
                text: text,
                field: field,
                onCommit: { commitPad(edge: edge) },
                onCancel: syncTextsFromConfig
            )
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
    }

    private var paddingEdgeGlyph: some View {
        let highlightTop = linkAllPadding || activePadEdge == .top
        let highlightBottom = linkAllPadding || activePadEdge == .bottom
        let highlightLeft = linkAllPadding || activePadEdge == .left
        let highlightRight = linkAllPadding || activePadEdge == .right

        return ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                )

            // Inner window rect
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(Color.secondary.opacity(0.14))
                .padding(11)

            // Top edge bar
            Capsule()
                .fill(highlightTop ? Color.accentColor : Color.secondary.opacity(0.32))
                .frame(width: 24, height: 3)
                .offset(y: -18)

            // Bottom edge bar
            Capsule()
                .fill(highlightBottom ? Color.accentColor : Color.secondary.opacity(0.32))
                .frame(width: 24, height: 3)
                .offset(y: 18)

            // Left edge bar
            Capsule()
                .fill(highlightLeft ? Color.accentColor : Color.secondary.opacity(0.32))
                .frame(width: 3, height: 20)
                .offset(x: -22)

            // Right edge bar
            Capsule()
                .fill(highlightRight ? Color.accentColor : Color.secondary.opacity(0.32))
                .frame(width: 3, height: 20)
                .offset(x: 22)
        }
    }

    private var addAppPopoverContent: some View {
        let existing = Set(floatAppList.map { $0.lowercased() })
        let suggestions = Self.commonApps.filter { !existing.contains($0.lowercased()) }

        return VStack(alignment: .leading, spacing: 10) {
            Text("Add Auto-Float App")
                .font(.system(size: 13, weight: .semibold))

            HStack(spacing: 6) {
                TextField("App name (e.g. Finder)", text: $customAppText)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .customApp)
                    .onSubmit {
                        addFloatApp(customAppText)
                        customAppText = ""
                        showAddAppPopover = false
                    }
                Button("Add") {
                    addFloatApp(customAppText)
                    customAppText = ""
                    showAddAppPopover = false
                }
                .disabled(customAppText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !suggestions.isEmpty {
                Divider()
                Text("Common Apps")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(suggestions, id: \.self) { app in
                            Button {
                                addFloatApp(app)
                                showAddAppPopover = false
                            } label: {
                                HStack {
                                    Text(app)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "plus.circle")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
        }
        .padding(12)
        .frame(width: 240)
    }

    private func hotkeyGroup(title: String, keys: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .frame(minWidth: 20, minHeight: 20)
                        .padding(.horizontal, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(Color.secondary.opacity(0.32), lineWidth: 1)
                        )
                }
            }
        }
    }

    @ViewBuilder
    private var layoutPreview: some View {
        let scaledGap = CGFloat(min(max(store.config.bspGap, 0), 64)) / 64.0 * 8.0 + 1.5
        let ratio = CGFloat(min(max(store.config.bspSplitRatio, 0.1), 0.9))

        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                )

            if store.config.bspLayout == "bsp" {
                GeometryReader { geo in
                    let innerW = max(10, geo.size.width - scaledGap)
                    let leftW = innerW * ratio
                    let rightW = innerW * (1.0 - ratio)
                    HStack(spacing: scaledGap) {
                        tileRect(0.28)
                            .frame(width: leftW)
                        VStack(spacing: scaledGap) {
                            tileRect(0.20)
                            tileRect(0.14)
                        }
                        .frame(width: rightW)
                    }
                }
                .padding(6)
            } else if store.config.bspLayout == "stack" {
                ZStack {
                    tileRect(0.12).offset(x: -5, y: -4)
                    tileRect(0.20)
                    tileRect(0.30).offset(x: 5, y: 4)
                }
                .padding(11)
            } else {
                ZStack {
                    tileRect(0.18).frame(width: 58, height: 36).offset(x: -17, y: -9)
                    tileRect(0.28).frame(width: 58, height: 36).offset(x: 17, y: 9)
                }
            }
        }
        .animation(.easeInOut(duration: 0.16), value: store.config.bspLayout)
        .animation(.easeInOut(duration: 0.12), value: store.config.bspGap)
        .animation(.easeInOut(duration: 0.12), value: store.config.bspSplitRatio)
    }

    private func tileRect(_ opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            .fill(Color.accentColor.opacity(opacity))
            .overlay(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .stroke(Color.accentColor.opacity(0.5), lineWidth: 0.75)
            )
    }

    // MARK: - Helpers

    private func syncTextsFromConfig() {
        gapText = "\(store.config.bspGap)"
        ratioText = String(format: "%.2f", store.config.bspSplitRatio)
        topPadText = "\(store.config.bspTopPad)"
        bottomPadText = "\(store.config.bspBottomPad)"
        leftPadText = "\(store.config.bspLeftPad)"
        rightPadText = "\(store.config.bspRightPad)"
    }

    private func commitAllEditedFields() {
        commitGap()
        commitRatio()
        commitPad(edge: .top)
        commitPad(edge: .bottom)
        commitPad(edge: .left)
        commitPad(edge: .right)
    }

    private func commitGap() {
        if let v = Int(gapText.trimmingCharacters(in: .whitespaces)) {
            let clamped = min(max(v, 0), 64)
            store.config.bspGap = clamped
            gapText = "\(clamped)"
        } else {
            gapText = "\(store.config.bspGap)"
        }
    }

    private func commitRatio() {
        if let v = Double(ratioText.trimmingCharacters(in: .whitespaces)) {
            let clamped = min(max(v, 0.1), 0.9)
            store.config.bspSplitRatio = clamped
            ratioText = String(format: "%.2f", clamped)
        } else {
            ratioText = String(format: "%.2f", store.config.bspSplitRatio)
        }
    }

    private func commitPad(edge: PadEdge) {
        let raw: String
        switch edge {
        case .top: raw = topPadText
        case .bottom: raw = bottomPadText
        case .left: raw = leftPadText
        case .right: raw = rightPadText
        }
        guard let v = Int(raw.trimmingCharacters(in: .whitespaces)) else {
            syncTextsFromConfig()
            return
        }
        let clamped = min(max(v, 0), 64)
        if linkAllPadding {
            store.config.bspTopPad = clamped
            store.config.bspBottomPad = clamped
            store.config.bspLeftPad = clamped
            store.config.bspRightPad = clamped
        } else {
            switch edge {
            case .top: store.config.bspTopPad = clamped
            case .bottom: store.config.bspBottomPad = clamped
            case .left: store.config.bspLeftPad = clamped
            case .right: store.config.bspRightPad = clamped
            }
        }
        syncTextsFromConfig()
    }

    private func addFloatApp(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = floatAppList
        if !list.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            list.append(trimmed)
            store.config.bspFloatApps = list.joined(separator: ",")
        }
    }

    private func removeFloatApp(_ name: String) {
        let list = floatAppList.filter { $0 != name }
        store.config.bspFloatApps = list.joined(separator: ",")
    }
}

private struct BSPFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - 8. Daemon Tab

