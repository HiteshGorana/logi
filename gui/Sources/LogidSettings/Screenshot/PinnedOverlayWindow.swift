import AppKit
import CoreGraphics

final class NonActivatingKeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseButton: NSButton {
    var onMouseDownAction: ((NSButton, NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if let handler = onMouseDownAction {
            handler(self, event)
            isHighlighted = false
            return
        }
        super.mouseDown(with: event)
        isHighlighted = false
    }
}

final class FirstMouseDragView: NSView {
    var onDragDelta: ((CGFloat, CGFloat) -> Void)?
    private var lastMouse: NSPoint = .zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        lastMouse = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        let cur = NSEvent.mouseLocation
        onDragDelta?(cur.x - lastMouse.x, cur.y - lastMouse.y)
        lastMouse = cur
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
}

private func makeActiveMaterialView(frame: NSRect, cornerRadius: CGFloat) -> NSView {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
        let v = NSView(frame: frame)
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        v.layer?.cornerRadius = cornerRadius
        v.layer?.borderWidth = 1.0
        v.layer?.borderColor = NSColor.separatorColor.cgColor
        v.layer?.masksToBounds = true
        return v
    }
    let vev = NSVisualEffectView(frame: frame)
    vev.material = .popover
    vev.blendingMode = .behindWindow
    vev.state = .active
    vev.wantsLayer = true
    vev.layer?.cornerRadius = cornerRadius
    vev.layer?.borderWidth = 1.0
    vev.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
    vev.layer?.masksToBounds = true
    return vev
}

final class PinnedImageWindow: NSWindow {
    let pinnedImage: NSImage
    private var baseSize: NSSize
    private var imageView: NSImageView
    private var dashedBorderLayer: CAShapeLayer?
    private var progressLayer: CALayer?
    private var progressTimer: Timer?
    private var autoCloseDeadline: Date?
    private var autoCloseTotal: TimeInterval = 0

    // State
    private var clickThrough: Bool = false
    private var isLocked: Bool = false
    private var alwaysOnTop: Bool = true
    private var hideInScreenShare: Bool = false
    private var opacityLevel: CGFloat = 1.0
    private var zoomLevel: CGFloat = 1.0
    private var autoCloseMinutes: Int = 0

    // Independent AppKit panels
    private var controlsPanel: NonActivatingKeyPanel?
    private var clickThroughBtn: FirstMouseButton?
    private var moreBtn: FirstMouseButton?
    private var opacityPanel: NonActivatingKeyPanel?
    private var opacitySlider: NSSlider?
    private var opacityLabel: NSTextField?
    private var opacityClickMonitor: Any?
    private var opacityGlobalClickMonitor: Any?
    private var opacityKeyMonitor: Any?

    private var hudPanel: NonActivatingKeyPanel?
    private var hidePillTask: DispatchWorkItem?
    private var hideHudTask: DispatchWorkItem?
    private var autoCloseTask: DispatchWorkItem?

    private var dragStartMouse: NSPoint = .zero

    init(image: NSImage, screenFrame: CGRect) {
        self.pinnedImage = image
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
        self.isMovableByWindowBackground = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = NSView(frame: CGRect(origin: .zero, size: image.size))
        container.wantsLayer = true
        container.layer?.cornerRadius = 6
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 1.0
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        imageView.frame = container.bounds
        imageView.autoresizingMask = [.width, .height]
        container.addSubview(imageView)

        let dashed = CAShapeLayer()
        dashed.fillColor = nil
        dashed.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.65).cgColor
        dashed.lineWidth = 1.5
        dashed.lineDashPattern = [5, 4]
        dashed.isHidden = true
        container.layer?.addSublayer(dashed)
        self.dashedBorderLayer = dashed

        let prog = CALayer()
        prog.backgroundColor = NSColor.controlAccentColor.cgColor
        prog.frame = CGRect(x: 0, y: 0, width: 0, height: 2.5)
        prog.isHidden = true
        container.layer?.addSublayer(prog)
        self.progressLayer = prog

        self.contentView = container
        updateDashedPath()
        setupControlsPanel()
        setupTracking()
        schedulePillAutoHide()
    }

    override var canBecomeKey: Bool { true }

    private func updateDashedPath() {
        guard let dashed = dashedBorderLayer, let layer = contentView?.layer else { return }
        dashed.frame = layer.bounds
        dashed.path = CGPath(roundedRect: layer.bounds.insetBy(dx: 1, dy: 1), cornerWidth: 6, cornerHeight: 6, transform: nil)
    }

    private func setupTracking() {
        guard let v = contentView else { return }
        let area = NSTrackingArea(
            rect: v.bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        v.addTrackingArea(area)
    }

    override func mouseEntered(with event: NSEvent) {
        revealPillBriefly(autoHide: false)
        contentView?.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor
        if clickThrough { alphaValue = 0.30 }
    }

    override func mouseExited(with event: NSEvent) {
        schedulePillAutoHide()
        contentView?.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        if clickThrough { alphaValue = min(opacityLevel, 0.65) }
    }

    // MARK: - Pure AppKit Pill Panel (state = .active, acceptsFirstMouse = true)

    private func makePillButton(symbol: String, tooltip: String, x: CGFloat, action: Selector) -> FirstMouseButton {
        let btn = FirstMouseButton(frame: NSRect(x: x, y: 3, width: 28, height: 28))
        btn.isBordered = false
        btn.bezelStyle = .regularSquare
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        btn.imagePosition = .imageOnly
        btn.contentTintColor = NSColor.labelColor.withAlphaComponent(0.85)
        btn.toolTip = tooltip
        btn.target = self
        btn.action = action
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 14
        return btn
    }

    private func setupControlsPanel() {
        let pillW: CGFloat = 216
        let pillH: CGFloat = 34
        let pillRect = CGRect(x: frame.minX, y: frame.maxY + 8, width: pillW, height: pillH)
        let pill = NonActivatingKeyPanel(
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

        let bg = makeActiveMaterialView(frame: NSRect(x: 0, y: 0, width: pillW, height: pillH), cornerRadius: pillH / 2)

        // Group 1: Close, Click-through, Move (4pt spacing)
        let closeB = makePillButton(symbol: "xmark", tooltip: "Close (Esc, ⌘W)", x: 6, action: #selector(closeSelf))
        let ctB = makePillButton(symbol: "circle.dashed", tooltip: "Click-Through (⌃⌥P)", x: 38, action: #selector(toggleClickThrough))
        self.clickThroughBtn = ctB

        let dragV = FirstMouseDragView(frame: NSRect(x: 70, y: 3, width: 28, height: 28))
        dragV.toolTip = "Drag to Move"
        dragV.onDragDelta = { [weak self] dx, dy in self?.dragBy(dx: dx, dy: dy) }
        let dragImg = NSImageView(frame: NSRect(x: 6, y: 6, width: 16, height: 16))
        dragImg.image = NSImage(systemSymbolName: "arrow.up.and.down.and.arrow.left.and.right", accessibilityDescription: "Move")
        dragImg.contentTintColor = NSColor.labelColor.withAlphaComponent(0.85)
        dragV.addSubview(dragImg)

        // Group 2 (8pt gap): Edit, Copy
        let editB = makePillButton(symbol: "pencil", tooltip: "Open in Editor (⌘E)", x: 106, action: #selector(openInEditorAction))
        let copyB = makePillButton(symbol: "doc.on.doc", tooltip: "Copy (⌘C)", x: 138, action: #selector(menuCopy))

        // Group 3 (8pt gap): More "…" (native NSMenu on mouseDown)
        let moreB = makePillButton(symbol: "ellipsis", tooltip: "More Options", x: 178, action: #selector(noopAction))
        moreB.onMouseDownAction = { [weak self] btn, _ in
            self?.showMoreMenu(from: btn)
        }
        self.moreBtn = moreB

        bg.addSubview(closeB)
        bg.addSubview(ctB)
        bg.addSubview(dragV)
        bg.addSubview(editB)
        bg.addSubview(copyB)
        bg.addSubview(moreB)

        let track = NSTrackingArea(rect: bg.bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        bg.addTrackingArea(track)

        pill.contentView = bg
        pill.orderFront(nil)
        self.controlsPanel = pill
    }

    @objc private func noopAction() {}
    @objc private func openInEditorAction() { openInEditor() }

    private func syncAccessoryPositions() {
        if let pill = controlsPanel {
            let screenTop = screen?.frame.maxY ?? NSScreen.main?.frame.maxY ?? 1200
            let y = (frame.maxY + 8 + pill.frame.height <= screenTop) ? (frame.maxY + 8) : (frame.minY - 8 - pill.frame.height)
            pill.setFrameOrigin(NSPoint(x: frame.minX, y: y))
        }
        if let hud = hudPanel {
            hud.setFrameOrigin(NSPoint(x: frame.midX - hud.frame.width / 2, y: frame.midY - hud.frame.height / 2))
        }
    }

    func revealPillBriefly(autoHide: Bool = true) {
        hidePillTask?.cancel()
        controlsPanel?.alphaValue = 1.0
        if autoHide { schedulePillAutoHide() }
    }

    private func schedulePillAutoHide() {
        hidePillTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.opacityPanel == nil else { return }
            self.controlsPanel?.alphaValue = self.clickThrough ? 0.45 : 0.15
        }
        hidePillTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: task)
    }

    private func showHUD(_ text: String) {
        hideHudTask?.cancel()
        if hudPanel == nil {
            let p = NonActivatingKeyPanel(
                contentRect: CGRect(x: frame.midX - 60, y: frame.midY - 14, width: 120, height: 28),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            self.hudPanel = p
        }
        let bg = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 28))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        bg.layer?.cornerRadius = 14
        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        lbl.textColor = .white
        lbl.alignment = .center
        lbl.frame = NSRect(x: 6, y: 5, width: 108, height: 18)
        bg.addSubview(lbl)
        hudPanel?.contentView = bg
        syncAccessoryPositions()
        hudPanel?.orderFront(nil)

        let task = DispatchWorkItem { [weak self] in
            self?.hudPanel?.orderOut(nil)
        }
        hideHudTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: task)
    }

    // MARK: - Native NSMenu from "…" mouseDown

    private func showMoreMenu(from button: NSButton) {
        closeOpacityPanel()
        revealPillBriefly(autoHide: false)

        let menu = NSMenu()
        func add(_ title: String, icon: String, key: String = "", checked: Bool = false, action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: title)
            item.state = checked ? .on : .off
            menu.addItem(item)
        }
        add("Opacity…", icon: "circle.lefthalf.filled", action: #selector(menuOpenOpacity))
        menu.addItem(NSMenuItem.separator())
        add("Lock Position", icon: isLocked ? "lock.fill" : "lock.open", key: "l", checked: isLocked, action: #selector(menuLock))
        add("Reset", icon: "arrow.counterclockwise", key: "0", action: #selector(menuReset))
        menu.addItem(NSMenuItem.separator())
        add("Save…", icon: "square.and.arrow.down", key: "s", action: #selector(menuSave))
        add("Share…", icon: "square.and.arrow.up", action: #selector(menuShare))
        add("Duplicate Pin", icon: "plus.square.on.square", key: "d", action: #selector(menuDuplicate))
        menu.addItem(NSMenuItem.separator())
        add("Always on Top", icon: "pin.fill", checked: alwaysOnTop, action: #selector(menuAlwaysOnTop))
        add("Hide in Screen Sharing", icon: "eye.slash", checked: hideInScreenShare, action: #selector(menuHideShare))

        let acItem = NSMenuItem(title: "Auto-Close", action: nil, keyEquivalent: "")
        acItem.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "Auto-Close")
        let sub = NSMenu()
        for (label, mins) in [("Off", 0), ("5 min", 5), ("30 min", 30), ("1 hour", 60)] {
            let mi = NSMenuItem(title: label, action: #selector(menuAutoClose(_:)), keyEquivalent: "")
            mi.target = self
            mi.tag = mins
            mi.state = (autoCloseMinutes == mins) ? .on : .off
            sub.addItem(mi)
        }
        acItem.submenu = sub
        menu.addItem(acItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: button)
        schedulePillAutoHide()
    }

    // MARK: - Custom Borderless Opacity NSPanel (level = .statusBar + 1, state = .active)

    @objc private func menuOpenOpacity() {
        if opacityPanel != nil {
            closeOpacityPanel()
            return
        }
        guard let pill = controlsPanel else { return }
        let w: CGFloat = 210
        let h: CGFloat = 86
        let originX = min(pill.frame.minX, (screen?.frame.maxX ?? 1400) - w - 8)
        let originY = max(8, pill.frame.minY - h - 6)

        let panel = NonActivatingKeyPanel(
            contentRect: CGRect(x: originX, y: originY, width: w, height: h),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let bg = makeActiveMaterialView(frame: NSRect(x: 0, y: 0, width: w, height: h), cornerRadius: 12)

        let title = NSTextField(labelWithString: "Opacity")
        title.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        title.frame = NSRect(x: 12, y: h - 24, width: 80, height: 16)
        bg.addSubview(title)

        let valLbl = NSTextField(labelWithString: "\(Int((opacityLevel * 100).rounded()))%")
        valLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        valLbl.textColor = .secondaryLabelColor
        valLbl.alignment = .right
        valLbl.frame = NSRect(x: w - 62, y: h - 24, width: 50, height: 16)
        bg.addSubview(valLbl)
        self.opacityLabel = valLbl

        let slider = NSSlider(value: Double(opacityLevel), minValue: 0.25, maxValue: 1.0, target: self, action: #selector(opacitySliderChanged(_:)))
        slider.frame = NSRect(x: 12, y: 36, width: w - 24, height: 20)
        bg.addSubview(slider)
        self.opacitySlider = slider

        let presets: [(String, Int)] = [("100%", 100), ("65%", 65), ("35%", 35)]
        for (i, p) in presets.enumerated() {
            let b = FirstMouseButton(frame: NSRect(x: 12 + CGFloat(i) * 46, y: 8, width: 42, height: 22))
            b.title = p.0
            b.tag = p.1
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.target = self
            b.action = #selector(opacityPresetClicked(_:))
            bg.addSubview(b)
        }

        let resetB = FirstMouseButton(frame: NSRect(x: w - 54, y: 8, width: 44, height: 22))
        resetB.title = "Reset"
        resetB.isBordered = false
        resetB.font = NSFont.systemFont(ofSize: 11)
        resetB.target = self
        resetB.action = #selector(opacityResetClicked)
        bg.addSubview(resetB)

        panel.contentView = bg
        panel.orderFront(nil)
        self.opacityPanel = panel

        opacityClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] ev in
            guard let self, let op = self.opacityPanel else { return ev }
            if ev.window !== op { self.closeOpacityPanel() }
            return ev
        }
        opacityGlobalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.closeOpacityPanel()
        }
        opacityKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            if ev.keyCode == 53 { self?.closeOpacityPanel(); return nil }
            return ev
        }
    }

    @objc private func opacitySliderChanged(_ sender: NSSlider) {
        setOpacity(CGFloat(sender.doubleValue))
        opacityLabel?.stringValue = "\(Int((opacityLevel * 100).rounded()))%"
    }

    @objc private func opacityPresetClicked(_ sender: NSButton) {
        setOpacity(CGFloat(sender.tag) / 100.0)
        closeOpacityPanel()
    }

    @objc private func opacityResetClicked() {
        resetZoomAndOpacity()
        closeOpacityPanel()
    }

    private func closeOpacityPanel() {
        if let m = opacityClickMonitor { NSEvent.removeMonitor(m); opacityClickMonitor = nil }
        if let m = opacityGlobalClickMonitor { NSEvent.removeMonitor(m); opacityGlobalClickMonitor = nil }
        if let m = opacityKeyMonitor { NSEvent.removeMonitor(m); opacityKeyMonitor = nil }
        opacityPanel?.orderOut(nil)
        opacityPanel = nil
        opacitySlider = nil
        opacityLabel = nil
        schedulePillAutoHide()
    }

    // MARK: - Actions

    @objc func toggleClickThrough() {
        clickThrough.toggle()
        ignoresMouseEvents = clickThrough
        dashedBorderLayer?.isHidden = !clickThrough
        clickThroughBtn?.layer?.backgroundColor = clickThrough ? NSColor.controlAccentColor.cgColor : NSColor.clear.cgColor
        clickThroughBtn?.contentTintColor = clickThrough ? .white : NSColor.labelColor.withAlphaComponent(0.85)
        alphaValue = clickThrough ? min(opacityLevel, 0.65) : opacityLevel
        showHUD(clickThrough ? "Click-Through ON" : "Click-Through OFF")
        revealPillBriefly()
    }

    @objc private func menuLock() {
        isLocked.toggle()
        showHUD(isLocked ? "Locked" : "Unlocked")
    }

    @objc private func menuReset() { resetZoomAndOpacity() }
    @objc private func menuCopy() { copyImage() }
    @objc private func menuSave() { saveImage() }
    @objc private func menuShare() { shareImage() }
    @objc private func menuDuplicate() { duplicatePin() }

    @objc private func menuAlwaysOnTop() {
        alwaysOnTop.toggle()
        level = alwaysOnTop ? .floating : .normal
        showHUD(alwaysOnTop ? "Always on Top" : "Normal Level")
    }

    @objc private func menuHideShare() {
        hideInScreenShare.toggle()
        sharingType = hideInScreenShare ? .none : .readOnly
        showHUD(hideInScreenShare ? "Hidden in Share" : "Visible in Share")
    }

    @objc private func menuAutoClose(_ sender: NSMenuItem) {
        setAutoClose(minutes: sender.tag)
    }

    private func setAutoClose(minutes: Int) {
        autoCloseMinutes = minutes
        autoCloseTask?.cancel()
        progressTimer?.invalidate()
        progressTimer = nil
        guard minutes > 0 else {
            progressLayer?.isHidden = true
            showHUD("Auto-Close Off")
            return
        }
        let total = TimeInterval(minutes * 60)
        autoCloseTotal = total
        autoCloseDeadline = Date().addingTimeInterval(total)
        progressLayer?.isHidden = false
        showHUD(minutes == 60 ? "Closes in 1h" : "Closes in \(minutes)m")

        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateAutoCloseProgress() }
        }
        let task = DispatchWorkItem { [weak self] in self?.closeSelf() }
        autoCloseTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + total, execute: task)
    }

    private func updateAutoCloseProgress() {
        guard let deadline = autoCloseDeadline, autoCloseTotal > 0,
              let layer = contentView?.layer, let prog = progressLayer else { return }
        let rem = max(0, deadline.timeIntervalSinceNow)
        let frac = CGFloat(rem / autoCloseTotal)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        prog.frame = CGRect(x: 0, y: 0, width: layer.bounds.width * frac, height: 2.5)
        prog.backgroundColor = (rem <= 10 ? NSColor.systemOrange : NSColor.controlAccentColor).cgColor
        CATransaction.commit()
    }

    private func setOpacity(_ value: CGFloat) {
        let clamped = max(0.25, min(1.0, value))
        opacityLevel = clamped
        alphaValue = clamped
        showHUD("Opacity \(Int((clamped * 100).rounded()))%")
        revealPillBriefly()
    }

    private func resetZoomAndOpacity() {
        zoomLevel = 1.0
        opacityLevel = 1.0
        alphaValue = clickThrough ? 0.65 : 1.0
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let next = CGRect(x: center.x - baseSize.width / 2, y: center.y - baseSize.height / 2, width: baseSize.width, height: baseSize.height)
        setFrame(next, display: true)
        updateDashedPath()
        syncAccessoryPositions()
        showHUD("100%")
    }

    private func dragBy(dx: CGFloat, dy: CGFloat) {
        guard !isLocked else { return }
        var next = NSPoint(x: frame.origin.x + dx, y: frame.origin.y + dy)
        if let sf = screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            let tol: CGFloat = 10
            var snapped = false
            if abs(next.x - sf.minX) < tol { next.x = sf.minX; snapped = true }
            else if abs((next.x + frame.width) - sf.maxX) < tol { next.x = sf.maxX - frame.width; snapped = true }
            if abs(next.y - sf.minY) < tol { next.y = sf.minY; snapped = true }
            else if abs((next.y + frame.height) - sf.maxY) < tol { next.y = sf.maxY - frame.height; snapped = true }
            if snapped {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
            }
        }
        setFrameOrigin(next)
        syncAccessoryPositions()
    }

    private func copyImage() {
        guard let tiff = pinnedImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        pb.setData(tiff, forType: .tiff)
        showHUD("Copied")
    }

    private func saveImage() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = ScreenshotPreferences.shared.resolveFilename()
        if panel.runModal() == .OK, let url = panel.url,
           let tiff = pinnedImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url, options: .atomic)
            showHUD("Saved")
        }
    }

    private func shareImage() {
        guard let v = controlsPanel?.contentView else { return }
        let picker = NSSharingServicePicker(items: [pinnedImage])
        picker.show(relativeTo: v.bounds, of: v, preferredEdge: .maxY)
    }

    private func duplicatePin() {
        guard let scr = screen ?? NSScreen.main else { return }
        ScreenshotOverlayController.shared.pinImage(pinnedImage, on: scr)
    }

    private func openInEditor() {
        ScreenshotOverlayController.shared.openInEditor(pinnedImage)
    }

    // MARK: - Mouse & Keyboard Events

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.option) {
            copyPixelHex(at: event.locationInWindow)
            return
        }
        if event.clickCount == 2 {
            resetZoomAndOpacity()
            return
        }
        dragStartMouse = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isLocked else { return }
        let cur = NSEvent.mouseLocation
        let dx = cur.x - dragStartMouse.x
        let dy = cur.y - dragStartMouse.y
        dragStartMouse = cur
        dragBy(dx: dx, dy: dy)
    }

    override func rightMouseDown(with event: NSEvent) {
        if let btn = moreBtn {
            showMoreMenu(from: btn)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.option) {
            setOpacity(opacityLevel + event.scrollingDeltaY * 0.01)
            return
        }
        let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.05 : 0.95
        zoomLevel = max(0.25, min(3.0, zoomLevel * factor))
        let newW = baseSize.width * zoomLevel
        let newH = baseSize.height * zoomLevel
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let next = CGRect(x: center.x - newW / 2, y: center.y - newH / 2, width: newW, height: newH)
        setFrame(next, display: true)
        updateDashedPath()
        syncAccessoryPositions()
        showHUD("\(Int((zoomLevel * 100).rounded()))%")
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.keyCode == 53 || (mods == [.command] && chars == "w") {
            closeSelf(); return
        }
        if mods == [.command] {
            switch chars {
            case "c": copyImage(); return
            case "e": openInEditor(); return
            case "l": menuLock(); return
            case "0": resetZoomAndOpacity(); return
            case "s": saveImage(); return
            case "d": duplicatePin(); return
            default: break
            }
        }
        if mods.isEmpty {
            switch chars {
            case "1": setOpacity(1.0); return
            case "2": setOpacity(0.65); return
            case "3": setOpacity(0.35); return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    private func copyPixelHex(at winPt: NSPoint) {
        guard let cg = pinnedImage.cgImage(forProposedRect: nil, context: nil, hints: nil),
              frame.width > 0, frame.height > 0 else { return }
        let px = max(0, min(cg.width - 1, Int((winPt.x / frame.width) * CGFloat(cg.width))))
        let py = max(0, min(cg.height - 1, Int(((frame.height - winPt.y) / frame.height) * CGFloat(cg.height))))
        guard let crop = cg.cropping(to: CGRect(x: px, y: py, width: 1, height: 1)) else { return }
        var pixel: [UInt8] = [0, 0, 0, 0]
        let cs = CGColorSpaceCreateDeviceRGB()
        if let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                               space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let hex = String(format: "#%02X%02X%02X", pixel[0], pixel[1], pixel[2])
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
        showHUD("Copied \(hex)")
    }

    @objc func closeSelf() {
        closeOpacityPanel()
        hidePillTask?.cancel()
        hideHudTask?.cancel()
        autoCloseTask?.cancel()
        progressTimer?.invalidate()
        progressTimer = nil
        controlsPanel?.orderOut(nil); controlsPanel = nil
        hudPanel?.orderOut(nil); hudPanel = nil
        ScreenshotOverlayController.shared.removePinned(self)
        orderOut(nil)
    }
}
