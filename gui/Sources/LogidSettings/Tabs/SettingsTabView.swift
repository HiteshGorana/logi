import AppKit
import ApplicationServices
import SwiftUI
import UniformTypeIdentifiers

struct SettingsTabView: View {
    @ObservedObject var store: ConfigStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var sysReduceMotion

    @AppStorage("appTheme") private var appThemeRaw: String = AppTheme.system.rawValue
    @AppStorage("dismissedFirstRunChecklist") private var dismissedChecklist: Bool = false
    @AppStorage("appReduceMotion") private var appReduceMotion: Bool = false
    @AppStorage("compactRows") private var compactRows: Bool = false

    @State private var updateStatus: String? = nil
    @State private var copiedPath: Bool = false
    @State private var copiedDiag: Bool = false
    @State private var showResetConfirm: Bool = false
    @State private var showValidityPopover: Bool = false
    @State private var ioFeedback: String? = nil
    @ObservedObject private var ssPrefs = ScreenshotPreferences.shared
    @State private var hasScreenRecording: Bool = ScreenshotPreferences.hasScreenRecordingPermission()

    private var currentTheme: AppTheme {
        AppTheme(rawValue: appThemeRaw) ?? .system
    }

    private var effectiveReduceMotion: Bool {
        sysReduceMotion || appReduceMotion
    }

    private var rowPadV: CGFloat {
        DS.rowVerticalPadding(compact: compactRows)
    }

    private var appVersionString: String {
        let ver = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Version \(ver) (build \(build))"
    }

    private var isSetupComplete: Bool {
        let hasDevice = store.live.name != "No device detected"
        let ax = AXIsProcessTrusted()
        let listen = CGPreflightListenEventAccess()
        return hasDevice && ax && listen && store.live.daemonInstalled
    }

    private var themeSubtext: String {
        switch currentTheme {
        case .system:
            return "Matches your macOS appearance automatically."
        case .light:
            return "Always use the bright Light appearance."
        case .dark:
            return "Always use the low-glare Dark appearance."
        }
    }

    private var lastSavedText: String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: store.configURL.path),
              let date = attrs[.modificationDate] as? Date else {
            return "Not saved yet"
        }
        let fmt = RelativeDateTimeFormatter()
        fmt.unitsStyle = .abbreviated
        return fmt.localizedString(for: date, relativeTo: Date())
    }

    private var configValidation: (valid: Bool, message: String) {
        let path = store.configURL.path
        guard FileManager.default.fileExists(atPath: path) else {
            return (false, "Config file does not exist at \(path).")
        }
        guard let text = try? String(contentsOf: store.configURL, encoding: .utf8) else {
            return (false, "Unable to read config file as UTF-8.")
        }
        var lineNo = 0
        for raw in text.components(separatedBy: .newlines) {
            lineNo += 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") { continue }
            if !line.contains("=") {
                return (false, "Syntax error on line \(lineNo): missing '='.")
            }
        }
        return (true, "Valid INI syntax.")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // MARK: App Identity Row
                SettingsCard {
                    HStack(spacing: 14) {
                        if let icon = NSApp.applicationIconImage {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Logid-C Settings")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Appearance, interface, and configuration preferences.")
                                .font(DS.rowSubtextFont)
                                .foregroundStyle(DS.secondaryText(for: scheme))
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 3) {
                            Button {
                                updateStatus = "Up to date"
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                    updateStatus = nil
                                }
                            } label: {
                                Label("Check for updates", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if let status = updateStatus {
                                Text(status)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.green)
                                    .transition(.opacity)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }

                // MARK: Appearance
                VStack(alignment: .leading, spacing: 0) {
                    SettingsSectionHeader(title: "Appearance")
                    SettingsCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Theme")
                                        .font(DS.rowTitleFont)
                                    Text(themeSubtext)
                                        .font(DS.rowSubtextFont)
                                        .foregroundStyle(DS.secondaryText(for: scheme))
                                        .id(currentTheme)
                                        .transition(.opacity)
                                }

                                Spacer()

                                HStack(spacing: 3) {
                                    ForEach(AppTheme.allCases) { theme in
                                        let isSelected = currentTheme == theme
                                        Button {
                                            let applyChange = {
                                                appThemeRaw = theme.rawValue
                                                theme.apply()
                                            }
                                            if effectiveReduceMotion {
                                                applyChange()
                                            } else {
                                                withAnimation(.easeInOut(duration: 0.2)) {
                                                    applyChange()
                                                }
                                            }
                                        } label: {
                                            HStack(spacing: 5) {
                                                Image(systemName: theme.symbolName)
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                Text(theme.title)
                                                    .font(.system(size: 12, weight: .medium))
                                            }
                                            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.85))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(isSelected ? Color.accentColor : Color.clear)
                                            )
                                            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(3)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(scheme == .dark ? 0.10 : 0.06))
                                )
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)
                    }
                }

                // MARK: Interface
                VStack(alignment: .leading, spacing: 0) {
                    SettingsSectionHeader(title: "Interface")
                    SettingsCard {
                        interfaceToggleRow(
                            title: "Setup checklist banner",
                            subtext: isSetupComplete
                                ? "Setup complete ✓"
                                : "Show onboarding checklist until device, permissions, and daemon are ready.",
                            isComplete: isSetupComplete,
                            isOn: Binding(
                                get: { !dismissedChecklist },
                                set: { dismissedChecklist = !$0 }
                            )
                        )

                        Divider().opacity(scheme == .dark ? 0.25 : 0.6).padding(.leading, 14)

                        interfaceToggleRow(
                            title: "Reduce motion",
                            subtext: "Disable cross-fades and tab transitions inside Logid-C Settings.",
                            isComplete: false,
                            isOn: $appReduceMotion
                        )

                        Divider().opacity(scheme == .dark ? 0.25 : 0.6).padding(.leading, 14)

                        interfaceToggleRow(
                            title: "Compact rows",
                            subtext: "Tighten vertical spacing in settings cards for denser layouts.",
                            isComplete: false,
                            isOn: $compactRows
                        )
                    }
                }

                // MARK: Config File
                VStack(alignment: .leading, spacing: 0) {
                    SettingsSectionHeader(title: "Config File")
                    SettingsCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("Configuration Path")
                                    .font(DS.rowTitleFont)

                                Spacer()

                                let validation = configValidation
                                Button {
                                    showValidityPopover.toggle()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: validation.valid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                            .font(.system(size: 10.5))
                                        Text(validation.valid ? "Valid" : "Invalid")
                                            .font(.system(size: 11, weight: .semibold))
                                    }
                                    .foregroundStyle(validation.valid ? Color.green : Color.red)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        (validation.valid ? Color.green : Color.red).opacity(scheme == .dark ? 0.18 : 0.12),
                                        in: Capsule()
                                    )
                                }
                                .buttonStyle(.plain)
                                .popover(isPresented: $showValidityPopover, arrowEdge: .bottom) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(validation.valid ? "Config Valid" : "Config Issue")
                                            .font(.system(size: 13, weight: .semibold))
                                        Text(validation.message)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                        if !validation.valid {
                                            Button("Open config in editor") {
                                                NSWorkspace.shared.open(store.configURL)
                                                showValidityPopover = false
                                            }
                                            .buttonStyle(.link)
                                            .font(.system(size: 12, weight: .medium))
                                        }
                                    }
                                    .padding(12)
                                    .frame(width: 240)
                                }

                                Text("Last saved \(lastSavedText)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(DS.secondaryText(for: scheme))
                            }

                            Text(store.configURL.path)
                                .font(DS.monoPathFont)
                                .foregroundStyle(DS.secondaryText(for: scheme))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)

                            HStack(spacing: 8) {
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([store.configURL])
                                } label: {
                                    Label("Reveal", systemImage: "folder")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    NSWorkspace.shared.open(store.configURL)
                                } label: {
                                    Label("Open", systemImage: "doc.text")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Menu {
                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(store.configURL.path, forType: .string)
                                        copiedPath = true
                                        ioFeedback = "Path copied to clipboard."
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { copiedPath = false }
                                    } label: {
                                        Label(copiedPath ? "Copied" : "Copy path", systemImage: copiedPath ? "checkmark" : "doc.on.doc")
                                    }

                                    Divider()

                                    Button {
                                        importConfig()
                                    } label: {
                                        Label("Import…", systemImage: "square.and.arrow.down")
                                    }

                                    Button {
                                        exportConfig()
                                    } label: {
                                        Label("Export…", systemImage: "square.and.arrow.up")
                                    }
                                } label: {
                                    Label("More", systemImage: "ellipsis.circle")
                                }
                                .menuStyle(.borderedButton)
                                .controlSize(.small)
                                .fixedSize()

                                Spacer()

                                Button {
                                    showResetConfirm = true
                                } label: {
                                    Text("Reset all settings…")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }

                            if let fb = ioFeedback {
                                Text(fb)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(DS.secondaryText(for: scheme))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)
                    }
                }

                // MARK: About
                VStack(alignment: .leading, spacing: 0) {
                    SettingsSectionHeader(title: "About")
                    SettingsCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Logid-C")
                                        .font(DS.rowTitleFont)
                                    Text("App \(appVersionString) · Daemon \(store.live.daemonRunning ? "Running" : "Stopped") · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
                                        .font(DS.rowSubtextFont)
                                        .foregroundStyle(DS.secondaryText(for: scheme))
                                }
                                Spacer()
                            }

                            HStack(spacing: 8) {
                                Button {
                                    if let url = URL(string: "https://github.com/hiteshgorana/logid-c") {
                                        NSWorkspace.shared.open(url)
                                    }
                                } label: {
                                    Label("Docs", systemImage: "book")
                                }

                                Button {
                                    if let url = URL(string: "https://github.com/hiteshgorana/logid-c/issues") {
                                        NSWorkspace.shared.open(url)
                                    }
                                } label: {
                                    Label("Report an issue", systemImage: "exclamationmark.bubble")
                                }

                                Button {
                                    copyDiagnostics()
                                } label: {
                                    Label(copiedDiag ? "Copied diagnostics" : "Copy diagnostics", systemImage: copiedDiag ? "checkmark" : "stethoscope")
                                }

                                Spacer()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)
                    }
                }

                // MARK: Screenshot
                VStack(alignment: .leading, spacing: 6) {
                    SettingsSectionHeader(title: "Screenshot")
                    SettingsCard {
                        // Screen Recording Permission Row
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Screen Recording Permission")
                                    .font(DS.rowTitleFont)
                                Text(hasScreenRecording ? "Granted — instant frozen overlay enabled." : "Required to capture screen content.")
                                    .font(DS.rowSubtextFont)
                                    .foregroundStyle(hasScreenRecording ? Color.green : DS.secondaryText(for: scheme))
                            }
                            Spacer()
                            if hasScreenRecording {
                                Label("Granted", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.green)
                            } else {
                                Button("Grant Access") {
                                    ScreenshotPreferences.requestScreenRecordingPermission()
                                    hasScreenRecording = ScreenshotPreferences.hasScreenRecordingPermission()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)

                        Divider().padding(.horizontal, 14)

                        // Hotkey + Save Folder
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Capture Area Hotkey")
                                    .font(DS.rowTitleFont)
                                Text("Global shortcut handled by logid daemon.")
                                    .font(DS.rowSubtextFont)
                                    .foregroundStyle(DS.secondaryText(for: scheme))
                            }
                            Spacer()
                            Text("⌘ ⇧ X")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)

                        Divider().padding(.horizontal, 14)

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Save Folder")
                                    .font(DS.rowTitleFont)
                                Text(ssPrefs.saveFolderPath)
                                    .font(DS.monoPathFont)
                                    .foregroundStyle(DS.secondaryText(for: scheme))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button("Choose…") {
                                let p = NSOpenPanel()
                                p.canChooseDirectories = true
                                p.canChooseFiles = false
                                if p.runModal() == .OK, let u = p.url {
                                    ssPrefs.saveFolderURL = u
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)

                        Divider().padding(.horizontal, 14)

                        // Format & Auto-action
                        HStack(spacing: 12) {
                            Text("Format & Auto-Action")
                                .font(DS.rowTitleFont)
                            Spacer()
                            Picker("", selection: $ssPrefs.formatRaw) {
                                ForEach(ExportFormat.allCases) { f in Text(f.label).tag(f.rawValue) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 150)

                            Picker("", selection: $ssPrefs.autoActionRaw) {
                                ForEach(ScreenshotAutoAction.allCases) { a in Text(a.label).tag(a.rawValue) }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 115)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)

                        Divider().padding(.horizontal, 14)

                        // Filename template
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Filename Template")
                                    .font(DS.rowTitleFont)
                                Text("Tokens: {date}, {time}, {app}")
                                    .font(DS.rowSubtextFont)
                                    .foregroundStyle(DS.secondaryText(for: scheme))
                            }
                            Spacer()
                            TextField("Screenshot-{date}-{time}-{app}", text: $ssPrefs.filenameTemplate)
                                .textFieldStyle(.roundedBorder)
                                .font(DS.monoPathFont)
                                .frame(width: 220)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)

                        Divider().padding(.horizontal, 14)

                        // Toggles: Quick Mode, Shutter Sound, First-Run Overlay
                        VStack(spacing: 8) {
                            Toggle("Quick mode (release to copy; press tool key within 1s to edit)", isOn: $ssPrefs.quickMode)
                            Toggle("Shutter sound on capture", isOn: $ssPrefs.shutterSound)
                            Toggle("Show first-run overlay hints", isOn: $ssPrefs.showFirstRunOverlay)
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.system(size: 13))
                        .padding(.horizontal, 14)
                        .padding(.vertical, rowPadV)
                    }
                }
            }
            .padding(18)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasScreenRecording = ScreenshotPreferences.hasScreenRecordingPermission()
        }
        .confirmationDialog("Reset all settings?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Back up first") {
                if exportConfig() {
                    store.config = LogidConfig()
                    store.saveAndReload()
                    ioFeedback = "Backed up and reset to defaults."
                }
            }
            Button("Reset All", role: .destructive) {
                store.config = LogidConfig()
                store.saveAndReload()
                ioFeedback = "Reset to defaults and reloaded."
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces your current configuration with defaults and reloads the daemon.")
        }
    }

    @ViewBuilder
    private func interfaceToggleRow(
        title: String,
        subtext: String,
        isComplete: Bool,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DS.rowTitleFont)
                Text(subtext)
                    .font(DS.rowSubtextFont)
                    .foregroundStyle(isComplete ? Color.green : DS.secondaryText(for: scheme))
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(isComplete)
                .opacity(isComplete ? (scheme == .dark ? 0.6 : 0.5) : 1.0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, rowPadV)
    }

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .data]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let src = panel.url {
            do {
                let data = try Data(contentsOf: src)
                try data.write(to: store.configURL, options: .atomic)
                store.load()
                ioFeedback = "Imported from \(src.lastPathComponent)."
            } catch {
                ioFeedback = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    @discardableResult
    private func exportConfig() -> Bool {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "config.ini"
        if panel.runModal() == .OK, let dst = panel.url {
            do {
                let data = try Data(contentsOf: store.configURL)
                try data.write(to: dst, options: .atomic)
                ioFeedback = "Exported to \(dst.lastPathComponent)."
                return true
            } catch {
                ioFeedback = "Export failed: \(error.localizedDescription)"
            }
        }
        return false
    }

    private func copyDiagnostics() {
        let diag = """
        Logid-C Diagnostics
        App: \(appVersionString)
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Theme: \(currentTheme.title)
        Device: \(store.live.name) (\(store.live.transport))
        Daemon: \(store.live.daemonRunning ? "Running" : "Stopped") (installed: \(store.live.daemonInstalled))
        Config: \(store.configURL.path) (\(configValidation.valid ? "Valid" : configValidation.message))
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diag, forType: .string)
        copiedDiag = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedDiag = false }
    }
}
