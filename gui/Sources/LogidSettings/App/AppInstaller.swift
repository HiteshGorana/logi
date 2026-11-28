import AppKit
import Foundation

@MainActor
enum AppInstaller {
    static func isInstalledInApplications() -> Bool {
        let path = Bundle.main.bundleURL.standardizedFileURL.path
        let userApps = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications").standardizedFileURL.path
        return path.hasPrefix("/Applications/") || path.hasPrefix(userApps + "/")
    }

    static func promptInstallIfNeeded() {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        guard bundleURL.pathExtension == "app" else { return }
        guard !isInstalledInApplications() else { return }

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Install Logid to Applications?"
        alert.informativeText = "Running Logid from /Applications keeps the background daemon, LaunchAgent, and macOS permissions working reliably."
        alert.addButton(withTitle: "Install to Applications")
        alert.addButton(withTitle: "Not Now")

        NSApplication.shared.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let fm = FileManager.default
        let systemApps = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let targetDir: URL
        if fm.isWritableFile(atPath: systemApps.path) {
            targetDir = systemApps
        } else {
            let userApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
            try? fm.createDirectory(at: userApps, withIntermediateDirectories: true)
            targetDir = userApps
        }

        let destURL = targetDir.appendingPathComponent(bundleURL.lastPathComponent)
        do {
            if fm.fileExists(atPath: destURL.path) {
                try fm.removeItem(at: destURL)
            }
            try fm.copyItem(at: bundleURL, to: destURL)

            let xattr = Process()
            xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            xattr.arguments = ["-dr", "com.apple.quarantine", destURL.path]
            xattr.standardOutput = FileHandle.nullDevice
            xattr.standardError = FileHandle.nullDevice
            try? xattr.run()
            xattr.waitUntilExit()

            let cfg = NSWorkspace.OpenConfiguration()
            cfg.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: destURL, configuration: cfg) { _, _ in
                DispatchQueue.main.async {
                    NSApplication.shared.terminate(nil)
                }
            }
        } catch {
            let errAlert = NSAlert()
            errAlert.alertStyle = .warning
            errAlert.messageText = "Could not install to \(targetDir.path)"
            errAlert.informativeText = error.localizedDescription
            errAlert.runModal()
        }
    }
}
