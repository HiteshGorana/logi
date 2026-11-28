import AppKit
import CoreGraphics
import SwiftUI

struct SnapWindowInfo: Identifiable {
    let id: Int
    let frame: CGRect // top-left screen coordinates matching display logical points
    let owner: String
}

final class OverlayPanelWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class ScreenshotOverlayController: NSObject, NSWindowDelegate {
    static let shared = ScreenshotOverlayController()

    private var overlayWindows: [OverlayPanelWindow] = []
    private var countdownWindow: OverlayPanelWindow?
    private var editorWindow: NSWindow?
    private var pinnedWindows: [PinnedImageWindow] = []
    private var isDismissing: Bool = false
    private var globalPinHotkeyMonitor: Any? = nil

    private func ensureGlobalPinHotkeys() {
        guard globalPinHotkeyMonitor == nil else { return }
        globalPinHotkeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let mods = event.modifierFlags.intersection([.control, .option, .shift, .command])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if chars == "p" && mods == [.control, .option] {
                Task { @MainActor in self?.pinnedWindows.last?.toggleClickThrough() }
            } else if chars == "p" && mods == [.control, .option, .shift] {
                Task { @MainActor in
                    let all = self?.pinnedWindows ?? []
                    for w in all { w.closeSelf() }
                }
            }
        }
    }

    private let lastRectKey = "logid.screenshot.lastSelectionRect"

    var lastSelectionRect: CGRect? {
        get {
            guard let s = UserDefaults.standard.string(forKey: lastRectKey) else { return nil }
            let r = NSRectFromString(s)
            return r.width > 8 && r.height > 8 ? r : nil
        }
        set {
            if let r = newValue {
                UserDefaults.standard.set(NSStringFromRect(r), forKey: lastRectKey)
            }
        }
    }

    func start(delay: Int = 0) {
        if delay > 0 {
            showCountdown(seconds: delay) { [weak self] in
                self?.presentOverlays()
            }
        } else {
            presentOverlays()
        }
    }

    private func showCountdown(seconds: Int, completion: @escaping () -> Void) {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let rect = CGRect(x: screen.frame.midX - 54, y: screen.frame.maxY - 96, width: 108, height: 42)
        let win = OverlayPanelWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        win.level = .screenSaver
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        self.countdownWindow = win

        func tick(_ remaining: Int) {
            if remaining <= 0 {
                win.orderOut(nil)
                self.countdownWindow = nil
                completion()
                return
            }
            let pill = Text("Capture in \(remaining)…")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.black.opacity(0.78)))
            win.contentView = NSHostingView(rootView: pill)
            win.orderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                tick(remaining - 1)
            }
        }
        tick(seconds)
    }

    private func presentOverlays() {
        overlayWindows.forEach { $0.orderOut(nil) }
        overlayWindows.removeAll()

        if ScreenshotPreferences.shared.shutterSound {
            NSSound(named: NSSound.Name("Grab"))?.play()
        }

        let mouseLoc = NSEvent.mouseLocation
        let screens = NSScreen.screens
        for (idx, screen) in screens.enumerated() {
            let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
            let cgFrozen: CGImage? = CGDisplayCreateImage(displayID) ?? Self.fallbackCaptureDisplay(displayIndex: idx + 1, totalDisplays: screens.count)
            guard let cgFrozen else { continue }
            let frozenImage = NSImage(cgImage: cgFrozen, size: screen.frame.size)
            let snapWindows = enumerateWindows(on: screen)

            let win = OverlayPanelWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.level = .screenSaver
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = false
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

            let rootView = ScreenshotOverlayView(
                frozenImage: frozenImage,
                frozenCG: cgFrozen,
                displayID: displayID,
                screenSize: screen.frame.size,
                snapWindows: snapWindows,
                onDismiss: { [weak self] in self?.fadeOutAndClose() },
                onPin: { [weak self] img in self?.pinImage(img, on: screen) },
                onOpenInEditor: { [weak self] img in self?.openInEditor(img) },
                onRecaptureWithDelay: { [weak self] delay in
                    self?.overlayWindows.forEach { $0.orderOut(nil) }
                    self?.overlayWindows.removeAll()
                    self?.start(delay: delay)
                }
            )

            win.contentView = NSHostingView(rootView: rootView)
            if NSMouseInRect(mouseLoc, screen.frame, false) {
                win.makeKeyAndOrderFront(nil)
            } else {
                win.orderFront(nil)
            }
            overlayWindows.append(win)
        }
        if overlayWindows.isEmpty {
            NSApp.terminate(nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func fallbackCaptureDisplay(displayIndex: Int, totalDisplays: Int) -> CGImage? {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("logid-freeze-\(UUID().uuidString).bmp")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        if totalDisplays > 1 {
            proc.arguments = ["-x", "-t", "bmp", "-D", "\(displayIndex)", tmp.path]
        } else {
            proc.arguments = ["-x", "-t", "bmp", tmp.path]
        }
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard proc.terminationStatus == 0,
              let img = NSImage(contentsOf: tmp),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        return cg
    }

    private func enumerateWindows(on screen: NSScreen) -> [SnapWindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let screenFrame = screen.frame
        let primaryH = NSScreen.screens.first?.frame.height ?? screenFrame.height
        let originTopLeft = CGPoint(x: screenFrame.minX, y: primaryH - screenFrame.maxY)

        var result: [SnapWindowInfo] = []
        for entry in list {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 40, bounds.height >= 40,
                  let num = entry[kCGWindowNumber as String] as? Int else { continue }
            let local = CGRect(
                x: bounds.minX - originTopLeft.x,
                y: bounds.minY - originTopLeft.y,
                width: bounds.width,
                height: bounds.height
            ).intersection(CGRect(origin: .zero, size: screenFrame.size))
            if local.width >= 40 && local.height >= 40 {
                let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
                result.append(SnapWindowInfo(id: num, frame: local, owner: owner))
            }
        }
        return result
    }

    func fadeOutAndClose() {
        guard !isDismissing else { return }
        guard !overlayWindows.isEmpty else {
            terminateIfIdle()
            return
        }
        isDismissing = true
        NSCursor.arrow.set()
        let wins = overlayWindows
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            for w in wins { w.animator().alphaValue = 0 }
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                for w in wins { w.orderOut(nil) }
                self?.overlayWindows.removeAll()
                self?.isDismissing = false
                self?.terminateIfIdle()
            }
        })
    }

    func pinImage(_ img: NSImage, on screen: NSScreen) {
        ensureGlobalPinHotkeys()
        let pin = PinnedImageWindow(image: img, screenFrame: screen.frame)
        pin.makeKeyAndOrderFront(nil)
        pinnedWindows.append(pin)
        fadeOutAndClose()
    }

    func removePinned(_ win: PinnedImageWindow) {
        pinnedWindows.removeAll(where: { $0 === win })
        terminateIfIdle()
    }

    func openInEditor(_ img: NSImage) {
        overlayWindows.forEach { $0.orderOut(nil) }
        overlayWindows.removeAll()
        NSCursor.arrow.set()
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1140, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.minSize = NSSize(width: 1100, height: 600)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.delegate = self
        win.center()
        win.contentView = NSHostingView(rootView: ScreenshotEditorView(baseImage: img))
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.editorWindow = win
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win === editorWindow {
            editorWindow = nil
            terminateIfIdle()
        }
    }

    private func terminateIfIdle() {
        if overlayWindows.isEmpty && editorWindow == nil && pinnedWindows.isEmpty {
            NSApp.terminate(nil)
        }
    }
}
