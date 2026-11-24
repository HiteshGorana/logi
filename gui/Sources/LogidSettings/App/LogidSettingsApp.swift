import AppKit
import SwiftUI

@main
struct LogidSettingsApp: App {
    @AppStorage("appTheme") private var appThemeRaw: String = AppTheme.system.rawValue

    private var appTheme: AppTheme {
        AppTheme(rawValue: appThemeRaw) ?? .system
    }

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
                .preferredColorScheme(appTheme.colorScheme)
        }
        .windowStyle(.automatic)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(.contentSize)
    }
}

