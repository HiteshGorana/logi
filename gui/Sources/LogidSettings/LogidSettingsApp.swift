import AppKit
import ApplicationServices
import SwiftUI

enum SettingsTab: Int, CaseIterable, Identifiable {
    case mouse = 1
    case gestures = 2
    case buttons = 3
    case keyboard = 4
    case trackpad = 5
    case tiling = 6
    case bsp = 7
    case daemon = 8

    var id: Int { rawValue }

    var isSystemTab: Bool {
        switch self {
        case .tiling, .bsp, .daemon: return true
        default: return false
        }
    }

    var title: String {
        switch self {
        case .mouse:    return "Mouse"
        case .gestures: return "Gestures"
        case .buttons:  return "Buttons"
        case .keyboard: return "Keyboard"
        case .trackpad: return "Trackpad"
        case .tiling:   return "Tiling"
        case .bsp:      return "BSP"
        case .daemon:   return "Daemon"
        }
    }

    var symbol: String {
        switch self {
        case .mouse:    return "computermouse.fill"
        case .gestures: return "arrow.up.and.down.and.arrow.left.and.right"
        case .buttons:  return "button.horizontal.top.press.fill"
        case .keyboard: return "keyboard.fill"
        case .trackpad: return "rectangle.and.hand.point.up.left.filled"
        case .tiling:   return "rectangle.split.2x2.fill"
        case .bsp:      return "square.grid.2x2.fill"
        case .daemon:   return "gearshape.2.fill"
        }
    }
}

private struct TabBarPillButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isHovered: Bool
    let isFocused: Bool

    func makeBody(configuration: Configuration) -> some View {
        let fillOpacity: Double = {
            if configuration.isPressed { return 0.14 }
            if isSelected { return 0.09 }
            if isHovered { return 0.05 }
            return 0.0
        }()

        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(fillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isFocused ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .animation(.easeInOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeInOut(duration: 0.12), value: isHovered)
            .animation(.easeInOut(duration: 0.12), value: isSelected)
    }
}

struct PreferencesRootView: View {
    private struct SearchEntry: Identifiable {
        let id: String
        let title: String
        let keywords: String
        let tab: SettingsTab
    }

    private static let searchCatalog: [SearchEntry] = [
        SearchEntry(id: "dpi", title: "Pointer Speed (DPI)", keywords: "mouse dpi speed sensitivity", tab: .mouse),
        SearchEntry(id: "smartshift", title: "SmartShift Wheel Mode", keywords: "mouse ratchet freespin scroll wheel", tab: .mouse),
        SearchEntry(id: "disengage", title: "Auto-Disengage Threshold", keywords: "mouse smartshift threshold", tab: .mouse),
        SearchEntry(id: "thumb", title: "Thumb Wheel Action", keywords: "mouse thumb volume horizontal", tab: .mouse),
        SearchEntry(id: "gestures", title: "Thumb Button Gestures", keywords: "swipe up down left right mission control spaces", tab: .gestures),
        SearchEntry(id: "g_thresh", title: "Gesture Swipe Threshold", keywords: "gestures px sensitivity", tab: .gestures),
        SearchEntry(id: "buttons", title: "Mouse Button Remapping", keywords: "middle back forward mode shift", tab: .buttons),
        SearchEntry(id: "kb_fn", title: "Fn Lock & Host OS Layout", keywords: "keyboard mx keys macos windows", tab: .keyboard),
        SearchEntry(id: "kb_bl", title: "Keyboard Backlight", keywords: "keyboard brightness level", tab: .keyboard),
        SearchEntry(id: "kb_dis", title: "Disable Keys", keywords: "keyboard caps lock insert", tab: .keyboard),
        SearchEntry(id: "tp_en", title: "Trackpad Multitouch Gestures", keywords: "trackpad three four finger click tap swipe tiptap", tab: .trackpad),
        SearchEntry(id: "tiling", title: "Window Tiling & Snap Areas", keywords: "tiling snap drag edge shortcuts", tab: .tiling),
        SearchEntry(id: "bsp", title: "Automatic BSP / Stack Tiling", keywords: "bsp yabai skhd split ratio padding gap float apps", tab: .bsp),
        SearchEntry(id: "daemon", title: "Daemon Status & Permissions", keywords: "daemon restart stop launchagent accessibility input monitoring logs", tab: .daemon),
    ]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("dismissedFirstRunChecklist") private var dismissedChecklist: Bool = false
    @StateObject private var store = ConfigStore()
    @State private var selectedTab: SettingsTab = .mouse
    @State private var hoveredTab: SettingsTab? = nil
    @FocusState private var focusedTab: SettingsTab?
    @FocusState private var searchFocused: Bool
    @State private var showSavedCheck: Bool = false
    @State private var savedFadeToken: Int = 0
    @State private var permissionsMissing: Bool = false
    @State private var isApplying: Bool = false
    @State private var daemonPID: String? = nil
    @State private var daemonUptime: String? = nil
    @State private var showDiffPopover: Bool = false
    @State private var showSearchBar: Bool = false
    @State private var searchQuery: String = ""
    @State private var highlightedSetting: String? = nil
    @State private var lastConfigSnapshot: LogidConfig = LogidConfig()

    private var smoothAnim: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.15)
    }

    private var filteredSearchResults: [SearchEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Array(Self.searchCatalog.prefix(6)) }
        return Self.searchCatalog.filter {
            $0.title.lowercased().contains(q) || $0.keywords.lowercased().contains(q) || $0.tab.title.lowercased().contains(q)
        }
    }

    private var showChecklistBanner: Bool {
        guard !dismissedChecklist else { return false }
        let hasDevice = store.live.name != "No device detected"
        return !hasDevice || permissionsMissing || !store.live.daemonInstalled
    }

    private var isErrorStatus: Bool {
        let lower = store.statusMessage.lowercased()
        return lower.contains("error") || lower.contains("fail")
    }

    private func refreshPermissionsState() {
        let ax = AXIsProcessTrusted()
        let listen = CGPreflightListenEventAccess()
        permissionsMissing = !(ax && listen)
    }

    private func refreshDaemonMeta() {
        DispatchQueue.global(qos: .utility).async {
            let pidTask = Process()
            pidTask.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            pidTask.arguments = ["-x", "logid"]
            let pidPipe = Pipe()
            pidTask.standardOutput = pidPipe
            pidTask.standardError = FileHandle.nullDevice
            try? pidTask.run()
            pidTask.waitUntilExit()
            let pidStr = String(data: pidPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .split(whereSeparator: \.isNewline).first.map(String.init)

            var uptimeStr: String? = nil
            if let pid = pidStr {
                let psTask = Process()
                psTask.executableURL = URL(fileURLWithPath: "/bin/ps")
                psTask.arguments = ["-o", "etime=", "-p", pid]
                let psPipe = Pipe()
                psTask.standardOutput = psPipe
                psTask.standardError = FileHandle.nullDevice
                try? psTask.run()
                psTask.waitUntilExit()
                let raw = String(data: psPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let raw, !raw.isEmpty { uptimeStr = raw }
            }

            DispatchQueue.main.async {
                self.daemonPID = pidStr
                self.daemonUptime = uptimeStr
            }
        }
    }

    private var daemonPillDotColor: Color {
        if !store.live.daemonRunning { return Color.secondary.opacity(0.55) }
        if permissionsMissing { return .orange }
        return .green
    }

    private var daemonPillText: String {
        if !store.live.daemonRunning { return "Daemon Stopped" }
        if permissionsMissing { return "Attention Needed" }
        return "Daemon Active"
    }

    private var daemonPillTooltip: String {
        if !store.live.daemonRunning {
            return "Daemon stopped · Click to open Daemon tab"
        }
        var parts: [String] = ["Running"]
        if let pid = daemonPID { parts.append("PID \(pid)") }
        if let up = daemonUptime { parts.append("up \(up)") }
        if permissionsMissing { parts.append("permissions missing") }
        parts.append("Click to manage")
        return parts.joined(separator: " · ")
    }

    private func badgeColor(for tab: SettingsTab) -> Color? {
        if tab == .daemon && (!store.live.daemonRunning || permissionsMissing) {
            return .orange
        }
        if store.hasUnsavedChanges(for: tab) {
            return .accentColor
        }
        return nil
    }

    private func badgeAccessibilitySuffix(for tab: SettingsTab) -> String {
        if tab == .daemon && (!store.live.daemonRunning || permissionsMissing) {
            return ", needs attention"
        }
        if store.hasUnsavedChanges(for: tab) {
            return ", unsaved changes"
        }
        return ""
    }

    private func moveTab(by delta: Int) {
        let all = SettingsTab.allCases
        guard let idx = all.firstIndex(of: selectedTab) else { return }
        let next = (idx + delta + all.count) % all.count
        withAnimation(.easeInOut(duration: 0.14)) {
            selectedTab = all[next]
            focusedTab = all[next]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 1px divider under the unified tab bar
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 1)

            // ⌘F Quick Search Bar
            if showSearchBar {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        TextField("Search settings…", text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .focused($searchFocused)
                            .onSubmit {
                                if let first = filteredSearchResults.first {
                                    jumpToSearchResult(first)
                                }
                            }
                            .onExitCommand {
                                withAnimation(smoothAnim) {
                                    showSearchBar = false
                                    searchQuery = ""
                                }
                            }
                        Button {
                            withAnimation(smoothAnim) {
                                showSearchBar = false
                                searchQuery = ""
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.accentColor.opacity(0.45), lineWidth: 1)
                    )

                    if !filteredSearchResults.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(filteredSearchResults) { entry in
                                    Button {
                                        jumpToSearchResult(entry)
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: entry.tab.symbol)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(Color.accentColor)
                                            Text(entry.title)
                                                .font(.system(size: 11.5, weight: .medium))
                                            Text("· \(entry.tab.title)")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.bar)
                Divider()
            }

            // First-run checklist banner
            if showChecklistBanner {
                HStack(spacing: 12) {
                    Text("Setup:")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    checklistChip(done: store.live.name != "No device detected", label: "Device", target: .mouse)
                    checklistChip(done: !permissionsMissing, label: "Permissions", target: .daemon)
                    checklistChip(done: store.live.daemonInstalled, label: "Launch at login", target: .daemon)
                    Spacer()
                    Button("Dismiss") {
                        withAnimation(smoothAnim) { dismissedChecklist = true }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Color.accentColor.opacity(0.06))
                Divider()
            }

            if let hit = highlightedSetting {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle.magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.accentColor)
                    Text("Jumped to \(hit)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 5)
                .background(Color.accentColor.opacity(0.10))
                .transition(.opacity)
            }

            // Active Tab Content (Native Inset Grouped Form) + Bottom Scroll Fade
            ZStack(alignment: .bottom) {
                Group {
                    switch selectedTab {
                    case .mouse:    MouseTabView(store: store)
                    case .gestures: GesturesTabView(store: store)
                    case .buttons:  ButtonsTabView(store: store, onOpenGestures: {
                        withAnimation(smoothAnim) { selectedTab = .gestures }
                    })
                    case .keyboard: KeyboardTabView(store: store)
                    case .tiling:   TilingTabView(store: store)
                    case .trackpad: TrackpadTabView(store: store)
                    case .bsp:      BSPTabView(store: store)
                    case .daemon:   DaemonTabView(store: store)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Subtle bottom scroll fade
                LinearGradient(
                    colors: [Color(nsColor: .windowBackgroundColor).opacity(0), Color(nsColor: .windowBackgroundColor).opacity(0.65)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 14)
                .allowsHitTesting(false)
            }

            Divider()

            // Native Translucent macOS Footer Bar
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        selectedTab = .daemon
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(daemonPillDotColor)
                            .frame(width: 7, height: 7)
                        Text(daemonPillText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(
                                !store.live.daemonRunning
                                    ? Color.secondary
                                    : (permissionsMissing ? Color.orange : Color.primary.opacity(0.82))
                            )
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                !store.live.daemonRunning
                                    ? Color.primary.opacity(0.05)
                                    : (permissionsMissing ? Color.orange.opacity(0.12) : Color.primary.opacity(0.06))
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(
                                permissionsMissing && store.live.daemonRunning
                                    ? Color.orange.opacity(0.35)
                                    : Color.primary.opacity(0.08),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .help(daemonPillTooltip)

                if let bat = store.live.battery {
                    let hasRealReading = bat > 0
                    let shortName = store.live.name
                        .replacingOccurrences(of: "Logitech ", with: "")
                        .replacingOccurrences(of: "Wireless Mouse ", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    let batLabel = hasRealReading ? "\(bat)%" : (store.live.charging ? "Charging" : "—")
                    let batTooltip: String = {
                        let levelPart = hasRealReading ? "\(bat)%" : "Unknown"
                        let chargePart = store.live.charging ? " · Charging" : ""
                        return "\(store.live.name) · \(levelPart)\(chargePart)"
                    }()
                    Divider().frame(height: 14)
                    HStack(spacing: 4) {
                        if !shortName.isEmpty && shortName != "No device detected" {
                            Text(shortName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Label(batLabel, systemImage: store.live.charging ? "battery.100.bolt" : "battery.75")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(store.live.charging ? Color.green : Color.secondary)
                    }
                    .help(batTooltip)
                }

                if isErrorStatus && !store.statusMessage.isEmpty {
                    Divider().frame(height: 14)
                    HStack(spacing: 6) {
                        Text(store.statusMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(1)
                        Button("Show log") {
                            let errURL = URL(fileURLWithPath: "/tmp/logid-c.err")
                            let logURL = URL(fileURLWithPath: "/tmp/logid-c.log")
                            let target = FileManager.default.fileExists(atPath: errURL.path) ? errURL : logURL
                            NSWorkspace.shared.open(target)
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                    }
                    .transition(.opacity)
                } else if !store.hasUnsavedChanges && showSavedCheck {
                    Divider().frame(height: 14)
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                        Text(store.statusMessage == "Reverted" ? "Reverted" : "Saved & reloaded")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .transition(.opacity)
                }

                Spacer()

                if selectedTab != .daemon {
                    if store.hasUnsavedChanges {
                        Button {
                            showDiffPopover.toggle()
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 6, height: 6)
                                Text("Unsaved changes")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Click to review or revert individual changes")
                        .popover(isPresented: $showDiffPopover, arrowEdge: .top) {
                            diffPopoverContent
                        }
                    }

                    Button {
                        store.load()
                        store.refreshLive()
                        withAnimation {
                            showSavedCheck = false
                            store.statusMessage = "Reverted"
                        }
                    } label: {
                        Text("Revert")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(store.hasUnsavedChanges ? Color.primary : Color.secondary.opacity(0.65))
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(
                                        store.hasUnsavedChanges
                                            ? Color.primary.opacity(0.18)
                                            : Color.primary.opacity(0.08),
                                        lineWidth: 1
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(!store.hasUnsavedChanges || isApplying)

                    Button {
                        guard store.hasUnsavedChanges && !isApplying else { return }
                        isApplying = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            withAnimation {
                                store.saveAndReload()
                                isApplying = false
                            }
                            refreshDaemonMeta()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isApplying {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(.white)
                            }
                            Text(isApplying ? "Applying…" : "Save & Apply")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(
                            store.hasUnsavedChanges || isApplying
                                ? Color.white
                                : Color.secondary.opacity(0.75)
                        )
                        .padding(.horizontal, 13)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    store.hasUnsavedChanges || isApplying
                                        ? Color.accentColor
                                        : Color.primary.opacity(0.07)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!store.hasUnsavedChanges || isApplying)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .frame(width: 716, height: 595)
        .background(
            Group {
                Button("") {
                    withAnimation(smoothAnim) {
                        showSearchBar.toggle()
                        if showSearchBar { searchFocused = true }
                    }
                }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)

                Button("") {
                    withAnimation(smoothAnim) { store.undo() }
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!store.canUndo)
                .opacity(0)
                .frame(width: 0, height: 0)

                Button("") {
                    withAnimation(smoothAnim) { store.redo() }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!store.canRedo)
                .opacity(0)
                .frame(width: 0, height: 0)
            }
        )
        .onAppear {
            lastConfigSnapshot = store.config
            refreshPermissionsState()
            refreshDaemonMeta()
            DispatchQueue.main.async {
                NSApp.keyWindow?.initialFirstResponder = nil
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        .onChange(of: store.config) { newVal in
            store.recordUndoSnapshot(lastConfigSnapshot)
            lastConfigSnapshot = newVal
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissionsState()
            refreshDaemonMeta()
        }
        .onChange(of: selectedTab) { _ in
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        .onChange(of: store.statusMessage) { msg in
            guard !msg.isEmpty else { return }
            withAnimation { showSavedCheck = true }
            savedFadeToken += 1
            let token = savedFadeToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                if savedFadeToken == token {
                    withAnimation(.easeOut(duration: 0.35)) {
                        showSavedCheck = false
                    }
                }
            }
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 2) {
                    ForEach(SettingsTab.allCases) { tab in
                        if tab == .tiling {
                            Spacer().frame(width: 12)
                        }
                        let isSelected = selectedTab == tab
                        let isHovered = hoveredTab == tab
                        let isFocused = focusedTab == tab
                        let badge = badgeColor(for: tab)

                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                selectedTab = tab
                            }
                        } label: {
                            VStack(spacing: 2) {
                                ZStack(alignment: .topTrailing) {
                                    Image(systemName: tab.symbol)
                                        .font(.system(size: 16, weight: .medium))
                                        .symbolRenderingMode(.monochrome)
                                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.68))
                                        .frame(width: 28, height: 20)

                                    if let badge {
                                        Circle()
                                            .fill(badge)
                                            .frame(width: 5.5, height: 5.5)
                                            .offset(x: 2, y: -1)
                                    }
                                }
                                Text(tab.title)
                                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 72, height: 42)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(TabBarPillButtonStyle(
                            isSelected: isSelected,
                            isHovered: isHovered,
                            isFocused: isFocused
                        ))
                        .focused($focusedTab, equals: tab)
                        .onHover { hovering in
                            hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
                        }
                        .onMoveCommand { direction in
                            switch direction {
                            case .left: moveTab(by: -1)
                            case .right: moveTab(by: 1)
                            default: break
                            }
                        }
                        .keyboardShortcut(KeyEquivalent(Character("\(tab.rawValue)")), modifiers: .command)
                        .help("\(tab.title) (⌘\(tab.rawValue))")
                        .accessibilityLabel("\(tab.title) tab\(badgeAccessibilitySuffix(for: tab))")
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func jumpToSearchResult(_ entry: SearchEntry) {
        withAnimation(smoothAnim) {
            selectedTab = entry.tab
            showSearchBar = false
            searchQuery = ""
            highlightedSetting = entry.title
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if highlightedSetting == entry.title {
                withAnimation(smoothAnim) { highlightedSetting = nil }
            }
        }
    }

    private func checklistChip(done: Bool, label: String, target: SettingsTab) -> some View {
        Button {
            withAnimation(smoothAnim) { selectedTab = target }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 11))
                    .foregroundStyle(done ? Color.green : Color.orange)
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(done ? .secondary : .primary)
            }
        }
        .buttonStyle(.plain)
    }

    private var diffPopoverContent: some View {
        let diffs = store.unsavedDiffItems()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Unsaved Changes (\(diffs.count))")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if !diffs.isEmpty {
                    Button("Revert all") {
                        store.load()
                        showDiffPopover = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                }
            }

            if diffs.isEmpty {
                Text("Modified shortcut or key mapping.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(diffs) { item in
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.label)
                                        .font(.system(size: 12, weight: .medium))
                                    Text("\(item.oldValue) → \(item.newValue)")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Revert") {
                                    withAnimation(smoothAnim) {
                                        item.revert()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.accentColor)
                            }
                            Divider().opacity(0.4)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(12)
        .frame(width: 280)
    }
}

@main
struct LogidSettingsApp: App {
    init() {
        if CommandLine.arguments.contains("--self-test") {
            let ok = MouseDiagramGeometry.runSelfTest() && ThumbPadGeometry.runSelfTest()
            exit(ok ? 0 : 1)
        }
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.applicationIconImage = Self.makeNativeMouseIcon()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private static func makeNativeMouseIcon() -> NSImage {
        let size = NSSize(width: 512, height: 512)
        return NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 48, dy: 48)
            let path = NSBezierPath(roundedRect: inset, xRadius: 96, yRadius: 96)
            let grad = NSGradient(
                starting: NSColor(calibratedRed: 0.22, green: 0.56, blue: 1.0, alpha: 1.0),
                ending: NSColor(calibratedRed: 0.04, green: 0.34, blue: 0.88, alpha: 1.0)
            )
            grad?.draw(in: path, angle: -90)

            let cfg = NSImage.SymbolConfiguration(pointSize: 220, weight: .regular)
            if let sym = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(cfg) {
                let tinted = NSImage(size: sym.size, flipped: false) { r in
                    sym.draw(in: r)
                    NSColor.white.set()
                    r.fill(using: .sourceAtop)
                    return true
                }
                let x = (rect.width - sym.size.width) / 2
                let y = (rect.height - sym.size.height) / 2
                tinted.draw(at: NSPoint(x: x, y: y), from: .zero, operation: .sourceOver, fraction: 1.0)
            }
            return true
        }
    }

    var body: some Scene {
        Window("Logid-C Settings", id: "settings") {
            PreferencesRootView()
        }
        .windowStyle(.automatic)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(.contentSize)
    }
}
