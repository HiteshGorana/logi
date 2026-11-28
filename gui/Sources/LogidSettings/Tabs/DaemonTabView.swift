import ApplicationServices
import SwiftUI

struct DaemonTabView: View {
    @ObservedObject var store: ConfigStore
    @State private var isRestarting: Bool = false
    @State private var confirmStop: Bool = false
    @State private var accessibilityGranted: Bool = false
    @State private var inputMonitoringGranted: Bool = false
    @State private var screenRecordingGranted: Bool = false
    @State private var daemonPID: Int32? = nil
    @State private var daemonUptime: String = ""
    @State private var hasNewErrors: Bool = false
    @State private var lastSeenErrSize: UInt64 = 0

    private var missingPermissionCount: Int {
        (accessibilityGranted ? 0 : 1) +
        (inputMonitoringGranted ? 0 : 1) +
        (screenRecordingGranted ? 0 : 1)
    }

    private var affectedFeaturesText: String {
        var items: [String] = []
        if !accessibilityGranted {
            items.append("window tiling, snap areas, and global hotkeys")
        }
        if !inputMonitoringGranted {
            items.append("Logitech HID++ mouse & keyboard control")
        }
        if !screenRecordingGranted {
            items.append("screenshot capture and annotation")
        }
        return "Affected while missing: " + items.joined(separator: "; ") + "."
    }

    var body: some View {
        Form {
            // MARK: Status Card
            Section {
                HStack(alignment: .center, spacing: 12) {
                    SettingsIconBadge(
                        symbol: "gearshape.2.fill",
                        color: store.live.daemonRunning ? .green : .gray
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(store.live.daemonRunning ? "Background Daemon" : "Daemon stopped")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(store.live.daemonRunning ? .primary : .secondary)

                            if store.live.daemonRunning {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 6, height: 6)
                                    Text(runningChipText)
                                        .font(.caption2.monospacedDigit().weight(.medium))
                                        .foregroundStyle(.primary)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.12), in: Capsule())
                            }
                        }

                        if let path = store.live.daemonBinaryPath {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                            } label: {
                                Text(path)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .buttonStyle(.plain)
                            .help("Click to reveal in Finder")
                            .onHover { inside in
                                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                            }
                        } else {
                            Text("Binary not found — build with `make` first")
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                        }
                    }

                    Spacer()

                    if store.live.daemonRunning {
                        HStack(alignment: .center, spacing: 8) {
                            Button {
                                confirmStop = true
                            } label: {
                                Text("Stop")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.bordered)
                            .disabled(isRestarting)
                            .confirmationDialog(
                                "Stop Background Daemon?",
                                isPresented: $confirmStop,
                                titleVisibility: .visible
                            ) {
                                Button("Stop Daemon", role: .destructive) {
                                    store.stopDaemon()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                                        refreshRuntimeInfo()
                                    }
                                }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("Mouse button remapping, gestures, tiling, and trackpad actions will pause until started again.")
                            }

                            Button {
                                triggerRestart()
                            } label: {
                                HStack(spacing: 5) {
                                    if isRestarting {
                                        ProgressView()
                                            .controlSize(.small)
                                            .scaleEffect(0.75)
                                    }
                                    Text("Restart")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isRestarting)
                        }
                    } else {
                        Button("Start") {
                            store.startDaemon()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                refreshRuntimeInfo()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 2)
                .listRowBackground(store.live.daemonRunning ? nil : Color.secondary.opacity(0.08))
            } header: {
                Text("DAEMON STATUS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Launch at Login
            Section {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("macOS LaunchAgent")
                                .font(.system(size: 15))
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(store.live.daemonInstalled ? Color.green : Color.orange)
                                    .frame(width: 6, height: 6)
                                Text(store.live.daemonInstalled ? "Installed" : "Not installed")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(store.live.daemonInstalled ? .green : .orange)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                (store.live.daemonInstalled ? Color.green : Color.orange).opacity(0.12),
                                in: Capsule()
                            )
                        }
                        Text(store.live.daemonInstalled
                             ? "~/Library/LaunchAgents/com.logid-c.agent.plist"
                             : "Daemon will not start automatically at login")
                            .font(store.live.daemonInstalled ? .system(size: 11.5, design: .monospaced) : .system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if store.isUpdatingLaunchAgent {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text(store.live.daemonInstalled ? "Uninstalling…" : "Installing…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                    } else if store.live.daemonInstalled {
                        Button("Uninstall", role: .destructive) {
                            store.uninstallDaemon()
                        }
                        .buttonStyle(.bordered)
                        .foregroundStyle(.red)
                    } else {
                        Button("Install at login") {
                            store.installDaemon()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 2)

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show Menu Bar Icon")
                            .font(.system(size: 15))
                        Text("Displays battery level and quick daemon controls in the menu bar")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $store.config.menubarEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .padding(.vertical, 2)
            } header: {
                Text("LAUNCH AT LOGIN")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // MARK: Permissions
            Section {
                permissionRow(
                    title: "Accessibility",
                    subtext: "Required for window tiling, drag-to-edge snap areas, and global hotkeys",
                    granted: accessibilityGranted,
                    pane: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                )

                permissionRow(
                    title: "Input Monitoring",
                    subtext: "Required for Logitech HID++ mouse & keyboard control",
                    granted: inputMonitoringGranted,
                    pane: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
                )

                permissionRow(
                    title: "Screen Recording",
                    subtext: "Required for area screenshot capture & editor",
                    granted: screenRecordingGranted,
                    pane: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
                    requestScreenCapture: true
                )

                if missingPermissionCount > 0 {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                            .padding(.top, 1)
                        Text(affectedFeaturesText)
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                HStack {
                    Text("PERMISSIONS")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if missingPermissionCount > 0 {
                        Text("\(missingPermissionCount) of 3 permissions needed")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                    } else {
                        Label("All granted", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }
            }

            // MARK: Diagnostics
            Section {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Daemon Log")
                            .font(.system(size: 15))
                        Text("~/Library/Logs/logid-c.log")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()

                    HStack(spacing: 6) {
                        diagButton(title: "Open Log", symbol: "doc.text", showDot: false) {
                            if FileManager.default.fileExists(atPath: store.logURL.path) {
                                NSWorkspace.shared.open(store.logURL)
                            } else {
                                store.statusMessage = "No log file yet"
                            }
                        }

                        diagButton(title: "Open Errors", symbol: "exclamationmark.triangle", showDot: hasNewErrors) {
                            if FileManager.default.fileExists(atPath: store.errLogURL.path) {
                                NSWorkspace.shared.open(store.errLogURL)
                                markErrorsSeen()
                            } else {
                                store.statusMessage = "No error log yet"
                            }
                        }

                        diagButton(title: "Copy diagnostics", symbol: "doc.on.doc", showDot: false) {
                            copyDiagnostics()
                        }
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("DIAGNOSTICS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 16)
        }
        .onAppear {
            store.refreshDaemonStatus()
            refreshRuntimeInfo()
            refreshPermissions()
            checkErrorLog()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshDaemonStatus()
            refreshRuntimeInfo()
            refreshPermissions()
            checkErrorLog()
        }
    }

    private var runningChipText: String {
        var parts = ["Running"]
        if !daemonUptime.isEmpty { parts.append(daemonUptime) }
        if let pid = daemonPID { parts.append("PID \(pid)") }
        return parts.joined(separator: " · ")
    }

    private func diagButton(title: String, symbol: String, showDot: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .medium))
                Text(title)
                    .font(.system(size: 12, weight: .regular))
                if showDot {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 6, height: 6)
                }
            }
            .frame(height: 20)
            .padding(.horizontal, 6)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func permissionRow(title: String, subtext: String, granted: Bool, pane: String, requestScreenCapture: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(.system(size: 15))
                    if granted {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.green.opacity(0.75))
                            Text("Granted")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        HStack(spacing: 3) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.orange)
                            Text("Not granted")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                Text(subtext)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button("Open System Settings") {
                    if requestScreenCapture {
                        _ = CGRequestScreenCaptureAccess()
                    }
                    store.requestPermissions(openPane: pane)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private func triggerRestart() {
        isRestarting = true
        store.restartDaemon()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            isRestarting = false
            refreshRuntimeInfo()
        }
    }

    private func refreshRuntimeInfo() {
        if let pidText = try? String(contentsOfFile: "/tmp/logid-c.pid", encoding: .utf8),
           let pid = Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)),
           pid > 1, kill(pid, 0) == 0 {
            daemonPID = pid
            if let attrs = try? FileManager.default.attributesOfItem(atPath: "/tmp/logid-c.pid"),
               let mod = attrs[.modificationDate] as? Date {
                daemonUptime = formatUptime(Date().timeIntervalSince(mod))
            } else {
                daemonUptime = ""
            }
        } else {
            daemonPID = nil
            daemonUptime = ""
        }
    }

    private func formatUptime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "\(s)s" }
        let m = s / 60
        if m < 60 { return "\(m)m" }
        let h = m / 60
        if h < 24 { return "\(h)h \(m % 60)m" }
        let d = h / 24
        return "\(d)d \(h % 24)h"
    }

    private func refreshPermissions() {
        accessibilityGranted = AXIsProcessTrusted()
        inputMonitoringGranted = CGPreflightListenEventAccess()
        screenRecordingGranted = CGPreflightScreenCaptureAccess()
    }

    private func checkErrorLog() {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: store.errLogURL.path),
           let size = attrs[.size] as? UInt64, size > 0 {
            hasNewErrors = size > lastSeenErrSize
        } else {
            hasNewErrors = false
        }
    }

    private func markErrorsSeen() {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: store.errLogURL.path),
           let size = attrs[.size] as? UInt64 {
            lastSeenErrSize = size
        }
        hasNewErrors = false
    }

    private func copyDiagnostics() {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let lines = [
            "Logid-C Diagnostics",
            "macOS: \(os)",
            "Daemon: \(store.live.daemonRunning ? runningChipText : "Stopped")",
            "Binary: \(store.live.daemonBinaryPath ?? "Not found")",
            "LaunchAgent: \(store.live.daemonInstalled ? "Installed" : "Not installed")",
            "Accessibility: \(accessibilityGranted ? "Granted" : "Not granted")",
            "Input Monitoring: \(inputMonitoringGranted ? "Granted" : "Not granted")",
            "Screen Recording: \(screenRecordingGranted ? "Granted" : "Not granted")",
            "Device: \(store.live.name) (\(store.live.transport))",
        ]
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        store.statusMessage = "Diagnostics copied"
    }
}

