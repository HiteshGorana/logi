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

final class PinnedDragHandleView: NSView {
    weak var targetWindow: NSWindow?
    private var startMouse: NSPoint = .zero
    private var startOrigin: NSPoint = .zero

    override func mouseDown(with event: NSEvent) {
        startMouse = NSEvent.mouseLocation
        startOrigin = targetWindow?.frame.origin ?? .zero
    }

    override func mouseDragged(with event: NSEvent) {
        guard let win = targetWindow else { return }
        let cur = NSEvent.mouseLocation
        let next = NSPoint(x: startOrigin.x + (cur.x - startMouse.x),
                           y: startOrigin.y + (cur.y - startMouse.y))
        win.setFrameOrigin(next)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
}

final class PinnedImageWindow: NSWindow {
    private var currentZoom: CGFloat = 1.0
    private var baseSize: NSSize
    private var imageView: NSImageView
    private var clickThroughEnabled: Bool = false
    private var flagsMonitor: Any? = nil
    private var controlsWindow: NSWindow? = nil
    private var ghostBtn: NSButton? = nil

    init(image: NSImage, screenFrame: CGRect) {
        self.baseSize = image.size
        self.imageView = NSImageView(image: image)
        self.imageView.imageScaling = .scaleProportionallyUpOrDown

        let rect = CGRect(
            x: screenFrame.midX - image.size.width / 2,
            y: screenFrame.midY - image.size.height / 2,
            width: image.size.width,
            height: image.size.height
        )
        super.init(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.level = .floating
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = NSView(frame: CGRect(origin: .zero, size: image.size))
        container.wantsLayer = true
        container.layer?.cornerRadius = 8
        container.layer?.masksToBounds = true
        imageView.frame = container.bounds
        imageView.autoresizingMask = [.width, .height]
        container.addSubview(imageView)
        self.contentView = container

        // Always-clickable independent non-activating panel for ×, ◎, and ✥ drag handle
        let pillW: CGFloat = 76
        let pillRect = CGRect(x: rect.minX + 8, y: rect.maxY - 30, width: pillW, height: 22)
        let pill = NSPanel(
            contentRect: pillRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        pill.level = .statusBar
        pill.isOpaque = false
        pill.backgroundColor = .clear
        pill.hasShadow = true
        pill.ignoresMouseEvents = false
        pill.hidesOnDeactivate = false
        pill.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let pillView = NSView(frame: NSRect(x: 0, y: 0, width: pillW, height: 22))
        pillView.wantsLayer = true
        pillView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        pillView.layer?.cornerRadius = 11

        let closeBtn = NSButton(title: "×", target: self, action: #selector(closeSelf))
        closeBtn.bezelStyle = .circular
        closeBtn.toolTip = "Close"
        closeBtn.frame = NSRect(x: 3, y: 1, width: 20, height: 20)
        pillView.addSubview(closeBtn)

        let gBtn = NSButton(title: "◎", target: self, action: #selector(toggleClickThrough))
        gBtn.bezelStyle = .circular
        gBtn.toolTip = "Toggle Click-Through"
        gBtn.frame = NSRect(x: 28, y: 1, width: 20, height: 20)
        pillView.addSubview(gBtn)
        self.ghostBtn = gBtn

        let dragHandle = PinnedDragHandleView(frame: NSRect(x: 52, y: 1, width: 20, height: 20))
        dragHandle.targetWindow = self
        dragHandle.toolTip = "Drag to Move"
        let dragLabel = NSTextField(labelWithString: "✥")
        dragLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        dragLabel.textColor = .white.withAlphaComponent(0.9)
        dragLabel.alignment = .center
        dragLabel.frame = NSRect(x: 0, y: 2, width: 20, height: 18)
        dragHandle.addSubview(dragLabel)
        pillView.addSubview(dragHandle)

        pill.contentView = pillView
        self.controlsWindow = pill
        pill.orderFront(nil)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(syncControlsPosition),
            name: NSWindow.didMoveNotification,
            object: self
        )
    }

    @objc private func syncControlsPosition() {
        controlsWindow?.setFrameOrigin(NSPoint(x: frame.minX + 8, y: frame.maxY - 30))
    }

    @objc private func toggleClickThrough() {
        clickThroughEnabled.toggle()
        ignoresMouseEvents = clickThroughEnabled
        alphaValue = clickThroughEnabled ? 0.65 : 1.0
        ghostBtn?.contentTintColor = clickThroughEnabled ? .controlAccentColor : nil

        if clickThroughEnabled {
            if flagsMonitor == nil {
                flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                    guard let self, self.clickThroughEnabled else { return }
                    let optHeld = event.modifierFlags.contains(.option)
                    DispatchQueue.main.async {
                        self.ignoresMouseEvents = !optHeld
                        self.alphaValue = optHeld ? 1.0 : 0.65
                    }
                }
            }
        } else {
            removeFlagsMonitor()
        }
    }

    private func removeFlagsMonitor() {
        if let m = flagsMonitor {
            NSEvent.removeMonitor(m)
            flagsMonitor = nil
        }
    }

    override var canBecomeKey: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.option) {
            alphaValue = max(0.25, min(1.0, alphaValue + event.scrollingDeltaY * 0.01))
            return
        }
        let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.05 : 0.95
        currentZoom = max(0.25, min(3.0, currentZoom * factor))
        let newW = baseSize.width * currentZoom
        let newH = baseSize.height * currentZoom
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let nextFrame = CGRect(x: center.x - newW / 2, y: center.y - newH / 2, width: newW, height: newH)
        setFrame(nextFrame, display: true)
        controlsWindow?.setFrameOrigin(NSPoint(x: nextFrame.minX + 8, y: nextFrame.maxY - 30))
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            closeSelf()
            return
        }
        super.keyDown(with: event)
    }

    @objc private func closeSelf() {
        NotificationCenter.default.removeObserver(self)
        removeFlagsMonitor()
        if let pill = controlsWindow {
            pill.orderOut(nil)
            controlsWindow = nil
        }
        ScreenshotOverlayController.shared.removePinned(self)
        orderOut(nil)
    }
}

@MainActor
final class ScreenshotOverlayController: NSObject, NSWindowDelegate {
    static let shared = ScreenshotOverlayController()

    private var overlayWindows: [OverlayPanelWindow] = []
    private var countdownWindow: OverlayPanelWindow?
    private var editorWindow: NSWindow?
    private var pinnedWindows: [PinnedImageWindow] = []
    private var isDismissing: Bool = false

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
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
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
