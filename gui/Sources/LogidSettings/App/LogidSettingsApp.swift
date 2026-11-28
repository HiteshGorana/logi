import AppKit
import SwiftUI

@main
struct LogidSettingsApp: App {
    @AppStorage("appTheme") private var appThemeRaw: String = AppTheme.system.rawValue
    private let screenshotImage: NSImage?

    private var appTheme: AppTheme {
        AppTheme(rawValue: appThemeRaw) ?? .system
    }

    init() {
        let args = CommandLine.arguments
        if args.contains("--self-test") {
            let ok = MouseDiagramGeometry.runSelfTest() && ThumbPadGeometry.runSelfTest()
            exit(ok ? 0 : 1)
        }
        if args.contains("--radial") {
            self.screenshotImage = nil
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            DispatchQueue.main.async {
                RadialMenuController.shared.start()
            }
            app.run()
            exit(0)
        }
        if let idx = args.firstIndex(of: "--screenshot") {
            let nextIdx = idx + 1
            if nextIdx < args.count && !args[nextIdx].hasPrefix("-"),
               let img = NSImage(contentsOfFile: args[nextIdx]) {
                self.screenshotImage = img
                NSApplication.shared.setActivationPolicy(.regular)
                NSApplication.shared.applicationIconImage = Self.makeNativeMouseIcon()
                NSApplication.shared.activate(ignoringOtherApps: true)
            } else {
                self.screenshotImage = nil
                let app = NSApplication.shared
                app.setActivationPolicy(.accessory)
                DispatchQueue.main.async {
                    ScreenshotOverlayController.shared.start()
                }
                app.run()
                exit(0)
            }
        } else {
            self.screenshotImage = nil
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.applicationIconImage = Self.makeNativeMouseIcon()
            NSApplication.shared.activate(ignoringOtherApps: true)
            DispatchQueue.main.async {
                AppInstaller.promptInstallIfNeeded()
            }
        }
    }

    private static func makeNativeMouseIcon() -> NSImage {
        if let bundled = Bundle.main.image(forResource: "AppIcon") {
            return bundled
        }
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
        Window(screenshotImage != nil ? "Logid-C Screenshot" : "Logid-C Settings", id: "main") {
            if let img = screenshotImage {
                ScreenshotEditorView(baseImage: img)
            } else {
                PreferencesRootView()
            }
        }
        .windowStyle(.automatic)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(screenshotImage != nil ? .automatic : .contentSize)
    }
}

