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

final class PinnedImageWindow: NSWindow {
    private var currentZoom: CGFloat = 1.0
    private var baseSize: NSSize
    private var imageView: NSImageView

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

        let closeBtn = NSButton(title: "×", target: self, action: #selector(closeSelf))
        closeBtn.bezelStyle = .circular
        closeBtn.frame = NSRect(x: 8, y: image.size.height - 28, width: 20, height: 20)
        closeBtn.autoresizingMask = [.maxXMargin, .minYMargin]
        container.addSubview(closeBtn)

        self.contentView = container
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
        setFrame(CGRect(x: center.x - newW / 2, y: center.y - newH / 2, width: newW, height: newH), display: true)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            closeSelf()
            return
        }
        super.keyDown(with: event)
    }

    @objc private func closeSelf() {
        ScreenshotOverlayController.shared.removePinned(self)
        orderOut(nil)
    }
}

@MainActor
final class ScreenshotOverlayController {
    static let shared = ScreenshotOverlayController()

    private var overlayWindow: OverlayPanelWindow?
    private var editorWindow: NSWindow?
    private var pinnedWindows: [PinnedImageWindow] = []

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
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(delay)) { [weak self] in
                self?.presentOverlay()
            }
        } else {
            presentOverlay()
        }
    }

    private func presentOverlay() {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()

        guard let cgFrozen = CGDisplayCreateImage(displayID) else {
            NSApp.terminate(nil)
            return
        }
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
            screenSize: screen.frame.size,
            snapWindows: snapWindows,
            onDismiss: { [weak self] in self?.fadeOutAndClose() },
            onPin: { [weak self] img in self?.pinImage(img, on: screen) },
            onOpenInEditor: { [weak self] img in self?.openInEditor(img) },
            onRecaptureWithDelay: { [weak self] delay in
                self?.overlayWindow?.orderOut(nil)
                self?.overlayWindow = nil
                self?.start(delay: delay)
            }
        )

        win.contentView = NSHostingView(rootView: rootView)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.overlayWindow = win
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
        guard let win = overlayWindow else {
            terminateIfIdle()
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            win.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                win.orderOut(nil)
                self?.overlayWindow = nil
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
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.center()
        win.contentView = NSHostingView(rootView: ScreenshotEditorView(baseImage: img))
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.editorWindow = win
    }

    private func terminateIfIdle() {
        if overlayWindow == nil && editorWindow == nil && pinnedWindows.isEmpty {
            NSApp.terminate(nil)
        }
    }
}
