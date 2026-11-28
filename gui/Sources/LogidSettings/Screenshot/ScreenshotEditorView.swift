import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Vision

enum CaptureMode: String, CaseIterable, Identifiable {
    case region
    case window
    case fullScreen

    var id: String { rawValue }
    var label: String {
        switch self {
        case .region: return "Region"
        case .window: return "Window"
        case .fullScreen: return "Full Screen"
        }
    }
}

enum ScreenshotCapture {
    static func capture(mode: CaptureMode = .region) -> NSImage? {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("logid-shot-\(UUID().uuidString).png")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        switch mode {
        case .region:     proc.arguments = ["-i", "-x", tmp.path]
        case .window:     proc.arguments = ["-i", "-W", "-x", tmp.path]
        case .fullScreen: proc.arguments = ["-x", tmp.path]
        }
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return nil
        }
        guard proc.terminationStatus == 0,
              FileManager.default.fileExists(atPath: tmp.path),
              let img = NSImage(contentsOf: tmp) else {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        RecentCapturesStore.shared.record(tmp)
        return img
    }

    static func captureArea() -> NSImage? {
        capture(mode: .region)
    }
}

final class RecentCapturesStore: ObservableObject {
    static let shared = RecentCapturesStore()
    @Published var urls: [URL] = []

    func record(_ url: URL) {
        DispatchQueue.main.async {
            self.urls.removeAll(where: { $0 == url })
            self.urls.insert(url, at: 0)
            if self.urls.count > 8 { self.urls.removeLast() }
        }
    }
}

struct ScreenshotEditorView: View {
    @State var baseImage: NSImage
    @StateObject private var store = AnnotationStore()
    @ObservedObject private var recents = RecentCapturesStore.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var statusMessage: String? = nil
    @State private var editingTextID: UUID? = nil
    @State private var editingTextDraft: String = ""
    @State private var keyMonitor: Any? = nil

    // Width & radius field focus (never auto-focuses)
    @FocusState private var widthFieldFocused: Bool
    @State private var widthFieldText: String = "4"
    @FocusState private var radiusFieldFocused: Bool
    @State private var radiusFieldText: String = "0"
    @State private var toolbarWidth: CGFloat = 1140

    // Zoom, Pan, Cursor, Crop, OCR
    @State private var zoomFactor: CGFloat? = nil // nil = Fit
    @State private var lastFitScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var isSpacePressed: Bool = false
    @State private var cursorImgPoint: CGPoint? = nil
    @State private var cropRect: CGRect? = nil
    @State private var cropAspect: CropAspect = .free

    // Popovers & Alerts
    @State private var showLayersPopover: Bool = false
    @State private var showBeautifyPopover: Bool = false
    @State private var showExportPopover: Bool = false
    @State private var showStyleMorePopover: Bool = false
    @State private var showStepLegendPopover: Bool = false
    @State private var showClearStepsConfirm: Bool = false
    @State private var showDiscardConfirm: Bool = false
    @State private var pendingActionAfterDiscard: (() -> Void)? = nil
    @State private var isBoardMode: Bool = false
    @StateObject private var boardStore = BoardStore()
    @AppStorage("ss.exportCopyAndClose") private var persistedCopyAndClose: Bool = false
    @AppStorage("ss.exportFormat") private var persistedExportFormat: String = "png"
    @AppStorage("ss.exportQuality") private var persistedExportQuality: Double = 0.88
    @AppStorage("ss.exportScaleMode") private var persistedExportScaleMode: String = "1x"
    @AppStorage("ss.exportCustomWidth") private var persistedExportCustomWidth: Int = 1600
    @AppStorage("ss.exportDestination") private var persistedExportDest: String = "ask"
    @AppStorage("ss.exportCustomFolder") private var persistedExportCustomFolder: String = ""
    @AppStorage("ss.exportIncludeAnnotations") private var persistedIncludeAnnotations: Bool = true
    @AppStorage("ss.exportStripMetadata") private var persistedStripMetadata: Bool = true
    @AppStorage("ss.exportConvertSRGB") private var persistedConvertSRGB: Bool = false
    @AppStorage("ss.exportRevealAfterSave") private var persistedRevealAfterSave: Bool = false
    @AppStorage("ss.canvasBackdrop") private var canvasBackdropRaw: String = "neutral"
    @State private var lastSavedURL: URL? = nil
    @State private var customPresetName: String = ""

    private enum CanvasBackdrop: String, CaseIterable, Identifiable {
        case neutral, light, dark, checker
        var id: String { rawValue }
        var label: String {
            switch self {
            case .neutral: return "Neutral"
            case .light: return "Light"
            case .dark: return "Dark"
            case .checker: return "Checker"
            }
        }
    }

    private var canvasBackdrop: CanvasBackdrop {
        CanvasBackdrop(rawValue: canvasBackdropRaw) ?? .neutral
    }

    // Hover & full-screen chrome state
    @State private var hoveredTool: AnnotationTool? = nil
    @State private var hoveredStyle: StrokeStyleKind? = nil
    @State private var hoveredSwatch: String? = nil
    @State private var isFullScreen: Bool = false
    @State private var showChromeInFullScreen: Bool = true
    @State private var chromeHideTask: DispatchWorkItem? = nil
    @State private var isComparingOriginal: Bool = false
    @State private var hasDrawnFirstStroke: Bool = false
    @State private var detectedSensitiveRects: [CGRect] = []

    private var chromeVisible: Bool {
        !isFullScreen || showChromeInFullScreen
    }

    @ViewBuilder
    private var workspaceBackdropView: some View {
        switch canvasBackdrop {
        case .neutral:
            Color(white: scheme == .dark ? 0.11 : 0.72)
        case .light:
            Color(white: 0.94)
        case .dark:
            Color(white: 0.10)
        case .checker:
            Canvas { ctx, size in
                let step: CGFloat = 14
                for y in stride(from: 0, to: size.height, by: step) {
                    for x in stride(from: 0, to: size.width, by: step) {
                        let even = (Int(x / step) + Int(y / step)) % 2 == 0
                        ctx.fill(Path(CGRect(x: x, y: y, width: step, height: step)),
                                 with: .color(even ? Color(white: 0.78) : Color(white: 0.66)))
                    }
                }
            }
        }
    }

    var body: some View {
        Group {
            if isBoardMode {
                BoardEditorView(board: boardStore) {
                    isBoardMode = false
                }
            } else {
                singleEditorBody
            }
        }
    }

    private var toolbarLeadingInset: CGFloat {
        isFullScreen ? 14 : 76
    }

    private var singleEditorBody: some View {
        VStack(spacing: 0) {
            if chromeVisible {
                topToolbar
                contextualStyleBar
            }

            ZStack {
                workspaceBackdropView
                canvasArea

                // Vision-based redact bar ("N faces / sensitive text found. Blur?")
                if !detectedSensitiveRects.isEmpty {
                    VStack {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.yellow)
                            Text("\(detectedSensitiveRects.count) faces / sensitive text found. Blur?")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                            Button("Apply") { blurDetectedSecrets() }
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.accentColor))
                                .buttonStyle(.plain)
                            Button("Dismiss") { detectedSensitiveRects = [] }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.8))
                                .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.76)))
                        .padding(.top, 12)
                        Spacer()
                    }
                }
            }

            if chromeVisible {
                statusFooter
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 1100, minHeight: 600)
        .navigationTitle(store.isDirty ? "•" : "")
        .onChange(of: store.annotations.count) { cnt in
            if cnt > 0 && !hasDrawnFirstStroke { hasDrawnFirstStroke = true }
        }
        .onContinuousHover { phase in
            if case .active = phase, isFullScreen {
                revealFullScreenChrome()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            isFullScreen = true
            revealFullScreenChrome()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            isFullScreen = false
            showChromeInFullScreen = true
        }
        .overlay(alignment: .bottom) {
            if let msg = statusMessage {
                HStack(spacing: 10) {
                    Text(msg)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                    if let savedURL = lastSavedURL {
                        Button("Reveal") {
                            NSWorkspace.shared.activateFileViewerSelecting([savedURL])
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .buttonStyle(.plain)
                    }
                    if store.canUndo {
                        Button("Undo") {
                            store.undo()
                            statusMessage = nil
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.black.opacity(0.82)))
                .padding(.bottom, 40)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .sheet(isPresented: Binding(
            get: { editingTextID != nil },
            set: { if !$0 { commitTextEdit() } }
        )) {
            textEditSheet
        }
        .alert("Discard unsaved edits?", isPresented: $showDiscardConfirm) {
            Button("Discard", role: .destructive) {
                pendingActionAfterDiscard?()
                pendingActionAfterDiscard = nil
            }
            Button("Cancel", role: .cancel) {
                pendingActionAfterDiscard = nil
            }
        } message: {
            Text("Your current annotations haven't been saved yet.")
        }
        .alert("Clear all steps?", isPresented: $showClearStepsConfirm) {
            Button("Clear Steps", role: .destructive) {
                store.clearSteps()
                showToast("Cleared steps")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove all step markers from this screenshot?")
        }
        .onDrop(of: [.fileURL, .image], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
        .onChange(of: store.strokeWidth) { newVal in
            if !widthFieldFocused {
                widthFieldText = "\(Int(newVal.rounded()))"
            }
        }
        .onChange(of: widthFieldFocused) { focused in
            if !focused {
                commitWidthField()
            }
        }
        .onChange(of: store.cornerRadius) { newVal in
            if !radiusFieldFocused {
                radiusFieldText = "\(Int(newVal.rounded()))"
            }
        }
        .onChange(of: radiusFieldFocused) { focused in
            if !focused {
                commitRadiusField()
            }
        }
        .onAppear {
            widthFieldFocused = false
            widthFieldText = "\(Int(store.strokeWidth.rounded()))"
            radiusFieldFocused = false
            radiusFieldText = "\(Int(store.cornerRadius.rounded()))"
            applyAutoContrastDefaultColor(at: CGPoint(x: baseImage.size.width / 2, y: baseImage.size.height / 2))
            installKeyMonitor()
        }
        .onDisappear { removeKeyMonitor() }
    }

    private func commitWidthField() {
        if let v = Double(widthFieldText) {
            store.setStrokeWidth(CGFloat(v))
        }
        widthFieldText = "\(Int(store.strokeWidth.rounded()))"
    }

    private func commitRadiusField() {
        if let v = Double(radiusFieldText) {
            store.setCornerRadius(CGFloat(max(0, min(32, v))))
        }
        radiusFieldText = "\(Int(store.cornerRadius.rounded()))"
    }

    private func revealFullScreenChrome() {
        chromeHideTask?.cancel()
        if !showChromeInFullScreen {
            if reduceMotion { showChromeInFullScreen = true }
            else { withAnimation(.easeOut(duration: 0.15)) { showChromeInFullScreen = true } }
        }
        let task = DispatchWorkItem {
            if isFullScreen {
                if reduceMotion { showChromeInFullScreen = false }
                else { withAnimation(.easeIn(duration: 0.25)) { showChromeInFullScreen = false } }
            }
        }
        chromeHideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: task)
    }

    // MARK: - Unified Borderless Toolbar (traffic lights inline, 8pt gaps + 1px dividers, overflow » menu)

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 18)
    }

    private func openBoardMode() {
        if boardStore.cards.isEmpty {
            boardStore.addCard(image: baseImage, annotations: store.annotations)
        }
        isBoardMode = true
    }

    private var topToolbar: some View {
        let isCompact = toolbarWidth < 1180
        return HStack(spacing: 8) {
            // Tool groups separated by 8pt gaps (never clipped)
            HStack(spacing: 8) {
                ForEach(Array(AnnotationTool.toolGroups.enumerated()), id: \.offset) { _, group in
                    HStack(spacing: 2) {
                        ForEach(group) { tool in
                            toolButton(tool)
                        }
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            toolbarDivider

            // Undo / Redo (35% opacity when disabled)
            HStack(spacing: 2) {
                Button { store.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(store.canUndo ? 0.85 : 0.35))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(BorderlessHoverButtonStyle())
                .disabled(!store.canUndo)
                .help("Undo (⌘Z)")
                .accessibilityLabel("Undo")

                Button { store.redo() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(store.canRedo ? 0.85 : 0.35))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(BorderlessHoverButtonStyle())
                .disabled(!store.canRedo)
                .help("Redo (⇧⌘Z)")
                .accessibilityLabel("Redo")
            }

            if !isCompact {
                // Beautify, Layers, Recents
                HStack(spacing: 2) {
                    Button { showBeautifyPopover.toggle() } label: {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(store.beautify.isEnabled ? Color.accentColor : Color.primary.opacity(0.85))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(BorderlessHoverButtonStyle())
                    .help("Beautify Export")
                    .accessibilityLabel("Beautify Export")
                    .popover(isPresented: $showBeautifyPopover, arrowEdge: .bottom) {
                        beautifyPopover
                    }

                    Button { showLayersPopover.toggle() } label: {
                        Image(systemName: "square.3.layers.3d")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.85))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(BorderlessHoverButtonStyle())
                    .help("Layers (\(store.annotations.count))")
                    .accessibilityLabel("Layers")
                    .popover(isPresented: $showLayersPopover, arrowEdge: .bottom) {
                        layersPopover
                    }

                    if !recents.urls.isEmpty {
                        Menu {
                            ForEach(recents.urls, id: \.self) { url in
                                Button(url.lastPathComponent) {
                                    if let img = NSImage(contentsOf: url) {
                                        replaceImageWithConfirm(img)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .menuStyle(.borderlessButton)
                        .frame(width: 28, height: 28)
                        .help("Recent Captures")
                        .accessibilityLabel("Recent Captures")
                    }
                }

                toolbarDivider

                // Board in its own group
                Button { openBoardMode() } label: {
                    Image(systemName: "rectangle.3.group")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.85))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(BorderlessHoverButtonStyle())
                .help("Board")
                .accessibilityLabel("Board")
            }

            Spacer(minLength: 4)

            if isCompact {
                // Overflow "»" menu for lowest-priority items (Beautify, Layers, Board, Share)
                Menu {
                    Button { showBeautifyPopover = true } label: {
                        Label("Beautify Export", systemImage: "sparkles.rectangle.stack")
                    }
                    Button { showLayersPopover = true } label: {
                        Label("Layers (\(store.annotations.count))", systemImage: "square.3.layers.3d")
                    }
                    Button { openBoardMode() } label: {
                        Label("Board", systemImage: "rectangle.3.group")
                    }
                    Divider()
                    Button { shareComposite() } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .help("Share Screenshot")
                    if !recents.urls.isEmpty {
                        Menu("Recent Captures") {
                            ForEach(recents.urls, id: \.self) { url in
                                Button(url.lastPathComponent) {
                                    if let img = NSImage(contentsOf: url) {
                                        replaceImageWithConfirm(img)
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Text("»")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.90))
                        .frame(width: 26, height: 28)
                }
                .menuStyle(.borderlessButton)
                .tint(Color.primary.opacity(0.90))
                .fixedSize()
                .help("More tools")
                .accessibilityLabel("More tools")
                .popover(isPresented: $showBeautifyPopover, arrowEdge: .bottom) {
                    beautifyPopover
                }
                .popover(isPresented: $showLayersPopover, arrowEdge: .bottom) {
                    layersPopover
                }
            }

            toolbarDivider

            // Actions: Capture, Copy | ▾, Pin, (Share when wide), Save (only solid blue)
            HStack(spacing: 6) {
                Menu {
                    Button("Capture Region (⌘⇧X)") { requestRecapture(mode: .region, delay: 0) }
                    Button("Capture Window") { requestRecapture(mode: .window, delay: 0) }
                    Button("Capture Full Screen") { requestRecapture(mode: .fullScreen, delay: 0) }
                    Divider()
                    Button("Region — 3s Delay") { requestRecapture(mode: .region, delay: 3) }
                    Button("Region — 5s Delay") { requestRecapture(mode: .region, delay: 5) }
                    Button("Window — 3s Delay") { requestRecapture(mode: .window, delay: 3) }
                } label: {
                    Label("Capture", systemImage: "camera.viewfinder")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.90))
                        .lineLimit(1)
                } primaryAction: {
                    requestRecapture(mode: .region, delay: 0)
                }
                .menuStyle(.borderlessButton)
                .tint(Color.primary.opacity(0.90))
                .fixedSize()
                .help("Capture (⌘⇧X)")

                // Copy split button: Copy | ▾ (Copy as PNG, Copy text, Copy as Markdown link)
                HStack(spacing: 0) {
                    Button { copyComposite() } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.90))
                            .lineLimit(1)
                            .padding(.leading, 8)
                            .padding(.trailing, 5)
                            .frame(height: 28)
                    }
                    .buttonStyle(BorderlessHoverButtonStyle())
                    .help("Copy as PNG (⌘C)")

                    Rectangle()
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: 1, height: 14)

                    Menu {
                        Button("Copy as PNG (⌘C)") { copyComposite() }
                        Button("Copy Text (OCR)") { copyOCRText() }
                        Button("Copy as Markdown Link") { copyAsMarkdownLink() }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(0.90))
                            .frame(width: 18, height: 28)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .tint(Color.primary.opacity(0.90))
                    .fixedSize()
                    .help("Copy Options")
                }

                Button {
                    if let comp = AnnotationRenderer.renderComposite(
                        baseImage: baseImage, annotations: store.annotations,
                        beautify: store.beautify, exportScale: store.exportConfig.scale
                    ), let scr = NSScreen.main {
                        ScreenshotOverlayController.shared.pinImage(comp, on: scr)
                    }
                } label: {
                    Image(systemName: "pin")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.90))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(BorderlessHoverButtonStyle())
                .help("Pin Floating Image")
                .accessibilityLabel("Pin Floating Image")

                if !isCompact {
                    Button { shareComposite() } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.90))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(BorderlessHoverButtonStyle())
                    .help("Share")
                    .accessibilityLabel("Share Screenshot")
                }

                // Save pill: only solid blue button; faint divider before chevron
                HStack(spacing: 0) {
                    Button { saveComposite() } label: {
                        Label("Save", systemImage: "square.and.arrow.down")
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.leading, 12)
                            .padding(.trailing, 8)
                            .frame(height: 28)
                    }
                    .buttonStyle(.plain)
                    .help("Save (⌘S)")

                    Rectangle()
                        .fill(Color.white.opacity(0.28))
                        .frame(width: 1, height: 14)

                    Button { showExportPopover.toggle() } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.leading, 7)
                            .padding(.trailing, 10)
                            .frame(height: 28)
                    }
                    .buttonStyle(.plain)
                    .help("Export Options")
                    .accessibilityLabel("Export Options")
                    .popover(isPresented: $showExportPopover, arrowEdge: .bottom) {
                        exportPopover
                    }
                }
                .frame(minWidth: 96)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(.white)
                .background(Capsule().fill(Color.accentColor))
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, toolbarLeadingInset)
        .padding(.trailing, 14)
        .frame(height: 44)
        .background(.regularMaterial)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { toolbarWidth = geo.size.width }
                    .onChange(of: geo.size.width) { toolbarWidth = $0 }
            }
        )
    }

    // Fixed 32pt slot per tool; active = accent 15% tint + accent icon (Save is only solid blue)
    private func toolButton(_ tool: AnnotationTool) -> some View {
        let isSelected = store.activeTool == tool
        let isHovered = hoveredTool == tool
        let bgFill: Color = isSelected
            ? Color.accentColor.opacity(0.15)
            : (isHovered ? Color.primary.opacity(0.08) : Color.clear)
        let fgColor: Color = isSelected ? Color.accentColor : .primary.opacity(isHovered ? 1.0 : 0.85)

        return Button {
            store.activeTool = tool
            if tool != .crop { cropRect = nil }
        } label: {
            Image(systemName: tool.systemImage)
                .font(.system(size: 13.5, weight: .medium))
                .frame(width: 32, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(bgFill))
                .foregroundStyle(fgColor)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over in hoveredTool = over ? tool : (hoveredTool == tool ? nil : hoveredTool) }
        .help("\(tool.label) (\(tool.shortcutKey))")
        .accessibilityLabel("\(tool.label) tool, shortcut \(tool.shortcutKey)")
    }

    // MARK: - Contextual Style Bar (icons + tooltips, no text labels, More popover for line style & radius)

    private enum StyleContext {
        case emptySelect
        case arrowLine(isArrow: Bool)
        case shape
        case penHighlight(isHighlight: Bool)
        case text
        case step
        case blur
        case crop
        case spotlight
    }

    private var currentStyleContext: StyleContext {
        if let sel = store.selectedAnnotation {
            switch sel.kind {
            case .arrow: return .arrowLine(isArrow: true)
            case .line: return .arrowLine(isArrow: false)
            case .rectangle, .ellipse: return .shape
            case .freehand: return .penHighlight(isHighlight: false)
            case .highlighter: return .penHighlight(isHighlight: true)
            case .text: return .text
            case .step: return .step
            case .blur: return .blur
            case .spotlight: return .spotlight
            }
        }
        switch store.activeTool {
        case .arrow: return .arrowLine(isArrow: true)
        case .line: return .arrowLine(isArrow: false)
        case .rectangle, .ellipse: return .shape
        case .freehand: return .penHighlight(isHighlight: false)
        case .highlighter: return .penHighlight(isHighlight: true)
        case .text: return .text
        case .step: return .step
        case .blur: return .blur
        case .crop: return .crop
        case .spotlight: return .spotlight
        case .select: return .emptySelect
        }
    }

    private var contextualStyleBar: some View {
        HStack(spacing: 10) {
            // Active-tool chip at left
            Text(store.selectedAnnotation?.kind.displayName ?? store.activeTool.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
                .fixedSize()

            switch currentStyleContext {
            case .emptySelect:
                Image(systemName: "cursorarrow")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DS.secondaryText(for: scheme))
                Text("Select an object to edit")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DS.secondaryText(for: scheme))

            case .arrowLine(let isArrow):
                colorSwatchesRow(selectedColor: store.strokeColor,
                                 onSelect: { store.setStrokeColor($0) },
                                 onPick: { store.setStrokeColor($0, recordUndo: false) })
                toolbarDivider
                widthSliderControl
                if isArrow {
                    toolbarDivider
                    HStack(spacing: 2) {
                        ForEach(ArrowHeadStyle.allCases) { h in
                            let isSel = store.arrowHeadStyle == h
                            Button { store.setArrowHeadStyle(h) } label: {
                                Image(systemName: arrowHeadIcon(h))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .frame(width: 26, height: 22)
                                    .background(Capsule().fill(isSel ? Color.accentColor.opacity(0.15) : Color.clear))
                                    .foregroundStyle(isSel ? Color.accentColor : Color.primary.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                            .help(h.label)
                        }
                    }
                    .padding(2)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
                toolbarDivider
                styleMoreButton(includeRadius: false)

            case .shape:
                colorSwatchesRow(selectedColor: store.strokeColor,
                                 onSelect: { store.setStrokeColor($0) },
                                 onPick: { store.setStrokeColor($0, recordUndo: false) })
                toolbarDivider
                widthSliderControl
                toolbarDivider
                fillControl
                toolbarDivider
                styleMoreButton(includeRadius: true)

            case .penHighlight(let isHighlight):
                colorSwatchesRow(selectedColor: store.strokeColor,
                                 onSelect: { store.setStrokeColor($0) },
                                 onPick: { store.setStrokeColor($0, recordUndo: false) })
                toolbarDivider
                widthSliderControl
                toolbarDivider
                let op = isHighlight ? store.highlightOpacity : store.penOpacity
                HStack(spacing: 6) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .help("Opacity")
                    CompactSlider(
                        value: Binding(
                            get: { op },
                            set: {
                                if isHighlight { store.setHighlightOpacity($0, recordUndo: false) }
                                else { store.setPenOpacity($0, recordUndo: false) }
                            }
                        ),
                        range: 0.15...1.0,
                        onEditingChanged: { editing in
                            if editing { store.beginInteractiveEdit() } else { store.commitInteractiveEdit() }
                        }
                    )
                    .frame(width: 88)
                    .help("Opacity")
                    Text("\(Int((op * 100).rounded()))%")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .frame(width: 32, alignment: .trailing)
                }

            case .text:
                colorSwatchesRow(selectedColor: store.strokeColor,
                                 onSelect: { store.setStrokeColor($0) },
                                 onPick: { store.setStrokeColor($0, recordUndo: false) })
                toolbarDivider
                Picker("", selection: Binding(
                    get: { store.fontStyle },
                    set: { store.setFontStyle($0) }
                )) {
                    ForEach(AnnotationFontStyle.allCases) { f in Text(f.label).tag(f) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 148)
                .help("Font Style")

                HStack(spacing: 2) {
                    Button { store.setBold(!store.isBold) } label: {
                        Text("B").font(.system(size: 12, weight: .bold))
                            .frame(width: 24, height: 22)
                            .background(RoundedRectangle(cornerRadius: 5).fill(store.isBold ? Color.accentColor.opacity(0.15) : Color.clear))
                            .foregroundStyle(store.isBold ? Color.accentColor : Color.primary.opacity(0.85))
                    }.buttonStyle(.plain).help("Bold")

                    Button { store.setItalic(!store.isItalic) } label: {
                        Text("I").font(.system(size: 12, weight: .medium)).italic()
                            .frame(width: 24, height: 22)
                            .background(RoundedRectangle(cornerRadius: 5).fill(store.isItalic ? Color.accentColor.opacity(0.15) : Color.clear))
                            .foregroundStyle(store.isItalic ? Color.accentColor : Color.primary.opacity(0.85))
                    }.buttonStyle(.plain).help("Italic")
                }

                HStack(spacing: 5) {
                    Image(systemName: "textformat.size")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .help("Font Size")
                    CompactSlider(
                        value: Binding(
                            get: { store.fontSize },
                            set: { store.setFontSize($0, recordUndo: false) }
                        ),
                        range: 12...72,
                        onEditingChanged: { editing in
                            if editing { store.beginInteractiveEdit() } else { store.commitInteractiveEdit() }
                        }
                    )
                    .frame(width: 72)
                    .help("Font Size")
                    Text("\(Int(store.fontSize.rounded()))pt")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .frame(width: 30, alignment: .trailing)
                }

                toolbarDivider
                HStack(spacing: 2) {
                    ForEach(TextAlignKind.allCases) { al in
                        Button { store.setTextAlignment(al) } label: {
                            Image(systemName: al.systemImage)
                                .font(.system(size: 11))
                                .frame(width: 24, height: 22)
                                .background(RoundedRectangle(cornerRadius: 5).fill(store.textAlignment == al ? Color.accentColor.opacity(0.15) : Color.clear))
                                .foregroundStyle(store.textAlignment == al ? Color.accentColor : Color.primary.opacity(0.85))
                        }.buttonStyle(.plain).help("Text Alignment")
                    }
                }

                toolbarDivider
                Button { store.setHasFill(!store.hasFill) } label: {
                    Image(systemName: store.hasFill ? "rectangle.fill" : "rectangle")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 26, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(store.hasFill ? Color.accentColor.opacity(0.15) : Color.clear))
                        .foregroundStyle(store.hasFill ? Color.accentColor : Color.primary.opacity(0.85))
                }
                .buttonStyle(.plain)
                .help("Background Chip")

            case .step:
                colorSwatchesRow(selectedColor: store.strokeColor,
                                 onSelect: { store.setStrokeColor($0) },
                                 onPick: { store.setStrokeColor($0, recordUndo: false) })
                toolbarDivider

                Picker("", selection: Binding(
                    get: { store.stepStyle },
                    set: { store.setStepStyle($0) }
                )) {
                    ForEach(StepStyle.allCases) { s in Text(s.label).tag(s) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 184)
                .help("Marker Style")

                Picker("", selection: Binding(
                    get: { store.stepFormat },
                    set: { store.setStepFormat($0) }
                )) {
                    ForEach(StepFormat.allCases) { f in Text(f.label).tag(f) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 108)
                .help("Number Format")

                toolbarDivider
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .help("Marker Size")
                    CompactSlider(
                        value: Binding(
                            get: { store.stepSize },
                            set: { store.setStepSize($0, imageSize: baseImage.size, recordUndo: false) }
                        ),
                        range: 20...64,
                        onEditingChanged: { editing in
                            if editing { store.beginInteractiveEdit() } else { store.commitInteractiveEdit() }
                        }
                    )
                    .frame(width: 66)
                    .help("Marker Size")
                    Text("\(Int(store.stepSize.rounded()))")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .frame(width: 20, alignment: .trailing)
                }

                toolbarDivider
                Menu {
                    ForEach(1...5, id: \.self) { seq in
                        Button("Sequence \(seq)") { store.setStepSequence(seq) }
                    }
                    Divider()
                    Button("Start at \(store.stepStartAt + 1)") { store.setStepStartAt(min(99, store.stepStartAt + 1)) }
                    if store.stepStartAt > 1 {
                        Button("Start at \(store.stepStartAt - 1)") { store.setStepStartAt(max(1, store.stepStartAt - 1)) }
                    }
                } label: {
                    Text("#\(store.stepFormat.format(store.nextStepCounter))")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Sequence \(store.stepSequence) · Next: \(store.stepFormat.format(store.nextStepCounter)) (Start \(store.stepStartAt))")

                Button {
                    let next = !store.stepSnapToUI
                    store.stepSnapToUI = next
                    if next && store.detectedUIRects.isEmpty {
                        AnnotationRenderer.detectUIElements(in: baseImage) { rects in
                            store.detectedUIRects = rects
                            showToast("Snap UI: \(rects.count) elements")
                        }
                    }
                } label: {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 26, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(store.stepSnapToUI ? Color.accentColor.opacity(0.15) : Color.clear))
                        .foregroundStyle(store.stepSnapToUI ? Color.accentColor : Color.primary.opacity(0.85))
                }
                .buttonStyle(.plain)
                .help("Snap to UI Elements")

                Button { showStepLegendPopover.toggle() } label: {
                    Image(systemName: "list.number")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 26, height: 22)
                        .foregroundStyle(Color.primary.opacity(0.85))
                }
                .buttonStyle(BorderlessHoverButtonStyle())
                .help("Step Legend (\(store.allStepAnnotations.count))")
                .popover(isPresented: $showStepLegendPopover, arrowEdge: .bottom) {
                    stepLegendPopover
                }

                if !store.allStepAnnotations.isEmpty {
                    Button(role: .destructive) { showClearStepsConfirm = true } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(.borderless)
                    .help("Clear Steps")
                }

            case .blur:
                Picker("", selection: Binding(
                    get: { store.blurMode },
                    set: { store.setBlurMode($0) }
                )) {
                    ForEach(BlurMode.allCases) { m in Text(m.label).tag(m) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 186)
                .help("Blur Mode")

                if store.blurMode != .solid {
                    toolbarDivider
                    HStack(spacing: 6) {
                        Image(systemName: "drop.halffull")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DS.secondaryText(for: scheme))
                            .help("Blur Strength")
                        CompactSlider(
                            value: Binding(
                                get: { store.blurScale },
                                set: { store.setBlurScale($0, recordUndo: false) }
                            ),
                            range: 4...28,
                            onEditingChanged: { editing in
                                if editing { store.beginInteractiveEdit() } else { store.commitInteractiveEdit() }
                            }
                        )
                        .frame(width: 100)
                        .help("Blur Strength")
                        Text("\(Int(store.blurScale.rounded())) px")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(DS.secondaryText(for: scheme))
                            .frame(width: 34, alignment: .trailing)
                    }
                }

            case .crop:
                Picker("", selection: $cropAspect) {
                    ForEach(CropAspect.allCases) { a in Text(a.label).tag(a) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 186)
                .help("Aspect Ratio")

                toolbarDivider
                Button { autoCropBorders() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "crop")
                            .font(.system(size: 11, weight: .medium))
                        Text("Auto-crop borders")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Detect and crop solid border strips")

                if let r = cropRect, r.width > 4, r.height > 4 {
                    toolbarDivider
                    Text("\(Int(r.width.rounded())) × \(Int(r.height.rounded())) px")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DS.secondaryText(for: scheme))
                    Button { applyCrop(r) } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11.5, weight: .semibold))
                            .frame(width: 26, height: 22)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.15)))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Apply Crop")

                    Button { cropRect = nil } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(.borderless)
                    .help("Reset Crop")
                } else {
                    Text("Drag on image to crop")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                }

            case .spotlight:
                Image(systemName: "sun.max")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DS.secondaryText(for: scheme))
                Text("Drag to highlight a focus area")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DS.secondaryText(for: scheme))
            }

            // Selected annotation quick actions
            if let sel = store.selectedAnnotation {
                toolbarDivider
                HStack(spacing: 4) {
                    Button { store.bringToFront() } label: {
                        Image(systemName: "square.3.layers.3d.top.filled")
                    }.buttonStyle(.borderless).help("Bring to Front (⌘])")

                    Button { store.sendToBack() } label: {
                        Image(systemName: "square.3.layers.3d.bottom.filled")
                    }.buttonStyle(.borderless).help("Send to Back (⌘[)")
                }

                let deg = Int((sel.rotation * 180 / .pi).rounded())
                if deg != 0 {
                    Button { store.setRotation(0) } label: {
                        Label("\(deg)°", systemImage: "rotate.left")
                            .font(.system(size: 11).monospacedDigit())
                    }.buttonStyle(.bordered).controlSize(.small).help("Reset rotation")
                }

                if sel.kind == .text {
                    Button { beginTextEdit(sel) } label: {
                        Image(systemName: "pencil")
                    }.buttonStyle(.borderless).help("Edit Text")
                }

                Button { _ = store.duplicateSelected() } label: {
                    Image(systemName: "plus.square.on.square")
                }.buttonStyle(.borderless).help("Duplicate (⌘D)")

                Button(role: .destructive) { store.deleteSelected() } label: {
                    Image(systemName: "trash")
                }.buttonStyle(.borderless).help("Delete (⌫)")
            }

            Spacer(minLength: 0)
        }
        .padding(.leading, toolbarLeadingInset)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity)
        .frame(height: 40)
        .background(.ultraThinMaterial)
    }

    private func styleMoreButton(includeRadius: Bool) -> some View {
        Button { showStyleMorePopover.toggle() } label: {
            Canvas { ctx, size in
                var p = Path()
                p.move(to: CGPoint(x: 4, y: size.height / 2))
                p.addLine(to: CGPoint(x: size.width - 4, y: size.height / 2))
                let dash: [CGFloat]
                switch store.strokeStyle {
                case .solid: dash = []
                case .dashed: dash = [5, 3]
                case .dotted: dash = [1.5, 3]
                }
                ctx.stroke(p, with: .color(Color.primary.opacity(0.85)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: dash))
            }
            .frame(width: 32, height: 22)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .help("Line style: \(store.strokeStyle.label)" + (includeRadius ? " & corner radius" : ""))
        .accessibilityLabel("Line style")
        .popover(isPresented: $showStyleMorePopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .frame(width: 18)
                        .help("Line Style")
                    strokeStylePreviewPicker
                }
                if includeRadius {
                    HStack(spacing: 8) {
                        Image(systemName: "square.on.square.squareshade")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DS.secondaryText(for: scheme))
                            .frame(width: 18)
                            .help("Corner Radius")
                        radiusSliderControl
                    }
                }
            }
            .padding(12)
        }
    }

    private var radiusSliderControl: some View {
        HStack(spacing: 8) {
            CompactSlider(
                value: Binding(
                    get: { store.cornerRadius },
                    set: { store.setCornerRadius($0, recordUndo: false) }
                ),
                range: 0...32,
                onEditingChanged: { editing in
                    if editing { store.beginInteractiveEdit() } else { store.commitInteractiveEdit() }
                }
            )
            .frame(width: 100)
            .help("Corner Radius")

            HStack(spacing: 2) {
                TextField("", text: $radiusFieldText)
                    .focused($radiusFieldFocused)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(width: 22)
                    .onSubmit {
                        commitRadiusField()
                        radiusFieldFocused = false
                    }
                Text("px")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(DS.secondaryText(for: scheme))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(Color.primary.opacity(radiusFieldFocused ? 0.14 : 0.08))
            )
        }
    }

    private func arrowHeadIcon(_ style: ArrowHeadStyle) -> String {
        switch style {
        case .filled: return "arrow.up.right"
        case .open: return "chevron.right"
        case .doubleHead: return "arrow.left.and.right"
        case .curved: return "arrow.uturn.right"
        }
    }

    // Equal round swatches + recent colors + eyedropper + round picker swatch (no text label)
    private func colorSwatchesRow(
        selectedColor: AnnotationColor,
        onSelect: @escaping (AnnotationColor) -> Void,
        onPick: @escaping (AnnotationColor) -> Void
    ) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(AnnotationColor.presets.enumerated()), id: \.offset) { _, swatch in
                colorDot(swatch, selected: selectedColor.matchesRGB(swatch)) { onSelect(swatch) }
            }

            if !store.recentColors.isEmpty {
                Divider().frame(height: 12)
                ForEach(Array(store.recentColors.prefix(3).enumerated()), id: \.offset) { _, swatch in
                    colorDot(swatch, selected: selectedColor.matchesRGB(swatch)) { onSelect(swatch) }
                }
            }

            // Eyedropper
            Button {
                let sampler = NSColorSampler()
                sampler.show { picked in
                    if let c = picked {
                        onSelect(AnnotationColor(nsColor: c))
                    }
                }
            } label: {
                Image(systemName: "eyedropper")
                    .font(.system(size: 11))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .help("Eyedropper")

            // Plain color picker icon
            ZStack {
                Image(systemName: "paintpalette")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                ColorPicker("", selection: Binding(
                    get: { selectedColor.swiftUIColor },
                    set: { onPick(AnnotationColor(color: $0)) }
                ), supportsOpacity: true)
                .labelsHidden()
                .frame(width: 22, height: 22)
                .opacity(0.02)
            }
            .frame(width: 22, height: 22)
            .help("Custom Color")
        }
    }

    private func colorDot(_ color: AnnotationColor, selected: Bool, action: @escaping () -> Void) -> some View {
        let key = "\(color.r)-\(color.g)-\(color.b)"
        let isHovered = hoveredSwatch == key
        return Button(action: action) {
            Circle()
                .fill(color.swiftUIColor)
                .frame(width: 18, height: 18)
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.22), lineWidth: 1.0)
                )
                .overlay(
                    Circle()
                        .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 2.0)
                        .padding(-2.5)
                )
                .scaleEffect(isHovered && !reduceMotion ? 1.12 : 1.0)
        }
        .buttonStyle(.plain)
        .onHover { over in hoveredSwatch = over ? key : (hoveredSwatch == key ? nil : hoveredSwatch) }
    }

    // Width slider: darker track, 14pt knob, accent fill, inline "N px" field
    private var widthSliderControl: some View {
        HStack(spacing: 7) {
            Image(systemName: "lineweight")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(DS.secondaryText(for: scheme))
                .help("Stroke Width")
            CompactSlider(
                value: Binding(
                    get: { store.strokeWidth },
                    set: { store.setStrokeWidth($0, recordUndo: false) }
                ),
                range: 1...24,
                onEditingChanged: { editing in
                    if editing { store.beginInteractiveEdit() }
                    else { store.commitInteractiveEdit() }
                }
            )
            .frame(width: 108)
            .help("Stroke Width")

            HStack(spacing: 2) {
                TextField("", text: $widthFieldText)
                    .focused($widthFieldFocused)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(width: 22)
                    .onSubmit {
                        commitWidthField()
                        widthFieldFocused = false
                    }
                Text("px")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(DS.secondaryText(for: scheme))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(Color.primary.opacity(widthFieldFocused ? 0.14 : 0.08))
            )
        }
    }

    private var strokeStylePreviewPicker: some View {
        HStack(spacing: 2) {
            ForEach(StrokeStyleKind.allCases) { style in
                let isSelected = store.strokeStyle == style
                let isHovered = hoveredStyle == style
                Button { store.setStrokeStyle(style) } label: {
                    Canvas { ctx, size in
                        var p = Path()
                        p.move(to: CGPoint(x: 5, y: size.height / 2))
                        p.addLine(to: CGPoint(x: size.width - 5, y: size.height / 2))
                        let dash: [CGFloat]
                        switch style {
                        case .solid: dash = []
                        case .dashed: dash = [6, 4]
                        case .dotted: dash = [1.5, 3.5]
                        }
                        ctx.stroke(p, with: .color(isSelected ? Color.accentColor : .primary.opacity(0.82)),
                                   style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: dash))
                    }
                    .frame(width: 34, height: 22)
                    .background(
                        Capsule().fill(
                            isSelected ? Color.accentColor.opacity(0.15) : (isHovered ? Color.primary.opacity(0.08) : Color.clear)
                        )
                    )
                }
                .buttonStyle(.plain)
                .onHover { over in hoveredStyle = over ? style : (hoveredStyle == style ? nil : hoveredStyle) }
                .help(style.label)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    private var fillControl: some View {
        HStack(spacing: 5) {
            Button { store.setHasFill(!store.hasFill) } label: {
                Image(systemName: store.hasFill ? "square.fill" : "square")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(store.hasFill ? Color.accentColor.opacity(0.15) : Color.clear))
                    .foregroundStyle(store.hasFill ? Color.accentColor : Color.primary.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("Toggle Fill")

            if store.hasFill {
                ForEach(Array(AnnotationColor.presets.prefix(5).enumerated()), id: \.offset) { _, swatch in
                    colorDot(swatch, selected: store.fillColor.matchesRGB(swatch)) {
                        store.setFillColor(swatch.withAlpha(0.24))
                    }
                }
            }
        }
    }

    // MARK: - Canvas Area (dark neutral backdrop, 24pt padding, soft shadow, fit-to-window, pinch zoom, space-pan)

    private var canvasArea: some View {
        GeometryReader { geo in
            let imgSize = baseImage.size
            let availW = max(geo.size.width - 48, 100) // 24pt padding each side
            let availH = max(geo.size.height - 48, 100)
            let fitScale = min(1.0, min(availW / max(imgSize.width, 1), availH / max(imgSize.height, 1)))
            let effectiveScale = zoomFactor ?? fitScale
            let displaySize = CGSize(width: imgSize.width * effectiveScale, height: imgSize.height * effectiveScale)

            let needsScroll = effectiveScale > fitScale + 0.001
            ScrollView([.horizontal, .vertical], showsIndicators: needsScroll) {
                ZStack {
                    ScreenshotCanvasView(
                        baseImage: baseImage,
                        store: store,
                        scale: effectiveScale,
                        isSpacePanning: isSpacePressed,
                        isComparingOriginal: isComparingOriginal,
                        panOffset: $panOffset,
                        cropRect: $cropRect,
                        cropAspect: cropAspect,
                        cursorImgPoint: $cursorImgPoint,
                        onEditText: { ann in beginTextEdit(ann) }
                    )
                    .frame(width: displaySize.width, height: displaySize.height)
                    .offset(panOffset)
                    .shadow(color: Color.black.opacity(0.45), radius: 18, y: 8)
                    .onDrag {
                        if let data = AnnotationRenderer.encodeData(baseImage: baseImage, annotations: store.annotations, beautify: store.beautify) {
                            let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("LogidScreenshot.png")
                            try? data.write(to: tmp)
                            return NSItemProvider(contentsOf: tmp) ?? NSItemProvider()
                        }
                        return NSItemProvider()
                    }
                    .overlay(alignment: .topLeading) {
                        if let sel = store.selectedAnnotation {
                            let boxX = max(8, min(displaySize.width - 170, sel.rect.midX * effectiveScale - 80))
                            let boxY = max(6, sel.rect.minY * effectiveScale - 36)
                            HStack(spacing: 5) {
                                ForEach(Array(AnnotationColor.presets.prefix(4).enumerated()), id: \.offset) { _, swatch in
                                    Button { store.setStrokeColor(swatch) } label: {
                                        Circle()
                                            .fill(swatch.swiftUIColor)
                                            .frame(width: 12, height: 12)
                                            .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.75))
                                    }
                                    .buttonStyle(.plain)
                                }
                                Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 12)
                                Button { store.bringToFront() } label: {
                                    Image(systemName: "square.3.layers.3d.top.filled").font(.system(size: 10.5))
                                }.buttonStyle(.borderless).help("Bring to Front (⌘])")
                                Button { _ = store.duplicateSelected() } label: {
                                    Image(systemName: "plus.square.on.square").font(.system(size: 10.5))
                                }.buttonStyle(.borderless).help("Duplicate (⌘D)")
                                Button(role: .destructive) { store.deleteSelected() } label: {
                                    Image(systemName: "trash").font(.system(size: 10.5))
                                }.buttonStyle(.borderless).help("Delete (⌫)")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().stroke(Color.primary.opacity(0.14), lineWidth: 0.75))
                            .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                            .offset(x: boxX + panOffset.width, y: boxY + panOffset.height)
                        }
                    }
                }
                .padding(32)
                .frame(
                    minWidth: max(geo.size.width, displaySize.width + 64),
                    minHeight: max(geo.size.height, displaySize.height + 64)
                )
            }
            .gesture(
                MagnificationGesture().onChanged { val in
                    let base = zoomFactor ?? fitScale
                    zoomFactor = max(0.25, min(4.0, base * val))
                }
            )
            .onAppear { lastFitScale = fitScale }
            .onChange(of: fitScale) { lastFitScale = $0 }
        }
    }

    // MARK: - Status Footer (dimensions, cursor x,y, selection size, Fit · NN% zoom menu)

    private var statusFooter: some View {
        HStack(spacing: 14) {
            let pxW = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width ?? Int(baseImage.size.width)
            let pxH = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil)?.height ?? Int(baseImage.size.height)
            Text("\(pxW) × \(pxH) px")
                .font(.system(size: 11))
                .foregroundStyle(DS.secondaryText(for: scheme))

            if let pt = cursorImgPoint {
                Text("x: \(Int(pt.x.rounded())), y: \(Int(pt.y.rounded()))")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.secondaryText(for: scheme))
            }

            if let sel = store.selectedAnnotation {
                Text("Sel: \(Int(sel.rect.width.rounded())) × \(Int(sel.rect.height.rounded()))")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.secondaryText(for: scheme))
            }

            Spacer()

            if !hasDrawnFirstStroke && store.annotations.isEmpty {
                Text("Drag to annotate · Click any item to edit · Hold \\ to compare original")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.secondaryText(for: scheme))
                    .lineLimit(1)
                Spacer()
            }

            Menu {
                ForEach(CanvasBackdrop.allCases) { bg in
                    Button(bg.label) { canvasBackdropRaw = bg.rawValue }
                }
            } label: {
                Image(systemName: "checkerboard.rectangle")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.secondaryText(for: scheme))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Canvas background")

            let pct = Int(((zoomFactor ?? lastFitScale) * 100).rounded())
            let zoomLabel = zoomFactor == nil ? "Fit · \(pct)%" : "\(pct)%"
            HStack(spacing: 4) {
                Button {
                    let cur = zoomFactor ?? lastFitScale
                    zoomFactor = max(0.25, cur - 0.25)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.borderless)
                .help("Zoom Out (⌘−)")

                Menu {
                    Button("50%") { zoomFactor = 0.5; panOffset = .zero }
                    Button("100%") { zoomFactor = 1.0; panOffset = .zero }
                    Button("200%") { zoomFactor = 2.0; panOffset = .zero }
                    Divider()
                    Button("Fit to Window") { zoomFactor = nil; panOffset = .zero }
                } label: {
                    Text(zoomLabel)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Zoom (⌘+ / ⌘− / Pinch)")

                Button {
                    let cur = zoomFactor ?? lastFitScale
                    zoomFactor = min(4.0, cur + 0.25)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.borderless)
                .help("Zoom In (⌘+)")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
        .background(.ultraThinMaterial)
    }

    // MARK: - Popovers (Beautify, Layers, Export)

    private var beautifyPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Beautify Export").font(.headline)
            Picker("Background", selection: $store.beautify.background) {
                ForEach(BeautifyBackground.allCases) { b in Text(b.label).tag(b) }
            }
            .pickerStyle(.menu)

            if store.beautify.isEnabled {
                HStack {
                    Text("Padding").font(.caption).frame(width: 58, alignment: .leading)
                    Slider(value: $store.beautify.padding, in: 12...80).tint(.accentColor)
                    Text("\(Int(store.beautify.padding))").font(.caption.monospaced()).frame(width: 26)
                }
                HStack {
                    Text("Radius").font(.caption).frame(width: 58, alignment: .leading)
                    Slider(value: $store.beautify.cornerRadius, in: 0...28).tint(.accentColor)
                    Text("\(Int(store.beautify.cornerRadius))").font(.caption.monospaced()).frame(width: 26)
                }
                HStack {
                    Text("Shadow").font(.caption).frame(width: 58, alignment: .leading)
                    Slider(value: $store.beautify.shadowRadius, in: 0...48).tint(.accentColor)
                    Text("\(Int(store.beautify.shadowRadius))").font(.caption.monospaced()).frame(width: 26)
                }
                Toggle("macOS Window Frame", isOn: $store.beautify.showWindowFrame)
                    .font(.caption)
            }
        }
        .padding(14)
        .frame(width: 260)
    }

    private var stepLegendPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Step Legend").font(.headline)
                Spacer()
                Button("Copy Markdown") {
                    let md = store.exportStepLegendMarkdown()
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(md, forType: .string)
                    showToast("Copied Markdown Legend")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.allStepAnnotations.isEmpty)
            }
            if store.allStepAnnotations.isEmpty {
                Text("Click empty space with Step tool to add steps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        let steps = store.allStepAnnotations
                        ForEach(Array(steps.enumerated()), id: \.element.id) { idx, step in
                            HStack(spacing: 6) {
                                Text(step.formattedStepLabel)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(Circle().fill(step.strokeColor.swiftUIColor))
                                TextField("Caption…", text: Binding(
                                    get: { step.stepCaption },
                                    set: { store.setStepCaption(step.id, caption: $0) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))

                                Button {
                                    if idx > 0 { store.reorderStep(fromID: step.id, toID: steps[idx - 1].id) }
                                } label: {
                                    Image(systemName: "arrow.up").font(.system(size: 10))
                                }
                                .buttonStyle(.borderless)
                                .disabled(idx == 0)

                                Button {
                                    if idx + 1 < steps.count { store.reorderStep(fromID: step.id, toID: steps[idx + 1].id) }
                                } label: {
                                    Image(systemName: "arrow.down").font(.system(size: 10))
                                }
                                .buttonStyle(.borderless)
                                .disabled(idx + 1 >= steps.count)
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
        .padding(12)
        .frame(width: 320)
    }

    private var layersPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Layers (\(store.annotations.count))").font(.headline)
                Spacer()
                if !store.annotations.isEmpty {
                    Button("Clear") { store.clearAll() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
            if store.annotations.isEmpty {
                Text("No annotations yet").font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(store.annotations.reversed().enumerated()), id: \.element.id) { _, ann in
                            let isSel = store.selectedIDs.contains(ann.id)
                            HStack(spacing: 6) {
                                Circle().fill(ann.strokeColor.swiftUIColor).frame(width: 10, height: 10)
                                Text(ann.kind == .text ? "\"\(ann.text)\"" : ann.kind.displayName)
                                    .font(.system(size: 12))
                                    .opacity(ann.isHidden ? 0.45 : 1.0)
                                    .lineLimit(1)
                                Spacer()
                                Button { store.toggleHidden(ann.id) } label: {
                                    Image(systemName: ann.isHidden ? "eye.slash" : "eye").font(.system(size: 10.5))
                                }.buttonStyle(.borderless).help(ann.isHidden ? "Show" : "Hide")

                                Button { store.toggleLocked(ann.id) } label: {
                                    Image(systemName: ann.isLocked ? "lock.fill" : "lock.open").font(.system(size: 10.5))
                                }.buttonStyle(.borderless).help(ann.isLocked ? "Unlock" : "Lock")

                                Button { store.moveLayer(ann.id, delta: 1) } label: {
                                    Image(systemName: "arrow.up").font(.system(size: 9.5))
                                }.buttonStyle(.borderless).help("Move Up")

                                Button { store.moveLayer(ann.id, delta: -1) } label: {
                                    Image(systemName: "arrow.down").font(.system(size: 9.5))
                                }.buttonStyle(.borderless).help("Move Down")

                                Button {
                                    store.select(ann.id)
                                    store.deleteSelected()
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 10))
                                }.buttonStyle(.borderless).help("Delete")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(isSel ? Color.accentColor.opacity(0.18) : Color.clear))
                            .contentShape(Rectangle())
                            .onTapGesture { store.select(ann.id) }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(12)
        .frame(width: 230)
    }

    private var estimatedExportSizeString: String {
        let baseW = Int(baseImage.size.width)
        let baseH = Int(baseImage.size.height)
        let scaleMult: Double = persistedExportScaleMode == "2x" ? 2.0
            : (persistedExportScaleMode == "custom" ? Double(max(100, persistedExportCustomWidth)) / Double(max(1, baseW)) : 1.0)
        let pixels = Double(baseW) * scaleMult * Double(baseH) * scaleMult
        let bpp: Double
        switch persistedExportFormat {
        case "jpg": bpp = 0.25 + 0.9 * persistedExportQuality
        case "webp": bpp = 0.18 + 0.65 * persistedExportQuality
        default: bpp = 1.65
        }
        let bytes = max(4096, Int(pixels * bpp / 4.0))
        if bytes >= 1_048_576 {
            return String(format: "~%.1f MB", Double(bytes) / 1_048_576.0)
        }
        return "~\(bytes / 1024) KB"
    }

    private var exportFilenamePreview: String {
        let raw = store.exportConfig.filename.trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = raw.isEmpty ? "Screenshot" : raw
        let ext = persistedExportFormat == "jpg" ? "jpg" : (persistedExportFormat == "webp" ? "webp" : "png")
        return "\(stem).\(ext)"
    }

    private var exportPopover: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header: Title + Presets menu
            HStack {
                Text("Export")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.primary)
                Spacer()
                Menu {
                    Button("Web (JPG 1600px)") {
                        persistedExportFormat = "jpg"
                        store.exportConfig.format = .jpg
                        persistedExportQuality = 0.84
                        persistedExportScaleMode = "custom"
                        persistedExportCustomWidth = 1600
                    }
                    Button("Docs (PNG 1x)") {
                        persistedExportFormat = "png"
                        store.exportConfig.format = .png
                        persistedExportScaleMode = "1x"
                        store.exportConfig.scale = 1
                    }
                    Button("Retina (PNG 2x)") {
                        persistedExportFormat = "png"
                        store.exportConfig.format = .png
                        persistedExportScaleMode = "2x"
                        store.exportConfig.scale = 2
                    }
                    Button("Chat (WebP 1200px)") {
                        persistedExportFormat = "webp"
                        store.exportConfig.format = .png
                        persistedExportQuality = 0.80
                        persistedExportScaleMode = "custom"
                        persistedExportCustomWidth = 1200
                    }
                    Divider()
                    Button("Save Custom Preset") {
                        showToast("Saved custom export preset")
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("Presets")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(DS.secondaryText(for: scheme))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // Format segmented control + live estimated file size
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Format")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                    Spacer()
                    Text(estimatedExportSizeString)
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(DS.secondaryText(for: scheme))
                }
                ExportSegmentedControl(
                    options: [("png", "PNG"), ("jpg", "JPG"), ("webp", "WebP")],
                    selection: Binding(
                        get: { persistedExportFormat },
                        set: { val in
                            persistedExportFormat = val
                            store.exportConfig.format = (val == "jpg") ? .jpg : .png
                        }
                    )
                )
            }

            // Quality slider (JPG / WebP only)
            if persistedExportFormat != "png" {
                HStack(spacing: 8) {
                    Text("Quality")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                    CompactSlider(
                        value: Binding(
                            get: { CGFloat(persistedExportQuality) },
                            set: { persistedExportQuality = Double($0) }
                        ),
                        range: 0.5...1.0
                    )
                    Text("\(Int((persistedExportQuality * 100).rounded()))%")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .frame(width: 32, alignment: .trailing)
                }
            }

            // Scale: 1x / 2x / Custom + Fit to 1600px
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Scale")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                    Spacer()
                    Button("Fit to 1600px") {
                        persistedExportScaleMode = "custom"
                        persistedExportCustomWidth = 1600
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                }
                ExportSegmentedControl(
                    options: [("1x", "1x"), ("2x", "2x"), ("custom", "Custom")],
                    selection: Binding(
                        get: { persistedExportScaleMode },
                        set: { val in
                            persistedExportScaleMode = val
                            store.exportConfig.scale = (val == "2x") ? 2 : 1
                        }
                    )
                )
                if persistedExportScaleMode == "custom" {
                    let aspect = max(0.01, baseImage.size.height / max(baseImage.size.width, 1))
                    let outH = Int((Double(persistedExportCustomWidth) * aspect).rounded())
                    HStack(spacing: 6) {
                        Text("Width")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.secondaryText(for: scheme))
                        TextField("1600", value: $persistedExportCustomWidth, format: .number)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .frame(width: 64)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(DS.cardBorder(for: scheme), lineWidth: 1))
                        Text("× \(outH) px")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(DS.secondaryText(for: scheme))
                        Spacer()
                    }
                }
            }

            // Destination menu
            HStack {
                Text("Destination")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.secondaryText(for: scheme))
                Spacer()
                Picker("", selection: $persistedExportDest) {
                    Text("Ask each time").tag("ask")
                    Text("Pictures/Screenshots").tag("screenshots")
                    Text("Desktop").tag("desktop")
                    Text("Clipboard only").tag("clipboard")
                    Text("Custom folder…").tag("custom")
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .onChange(of: persistedExportDest) { val in
                    if val == "custom" && persistedExportCustomFolder.isEmpty {
                        let open = NSOpenPanel()
                        open.canChooseFiles = false
                        open.canChooseDirectories = true
                        if open.runModal() == .OK, let u = open.url {
                            persistedExportCustomFolder = u.path
                        } else {
                            persistedExportDest = "ask"
                        }
                    }
                }
            }

            // Filename field: 1px border, label "Filename", live preview with extension
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Filename")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                    Spacer()
                    Text(exportFilenamePreview)
                        .font(.system(size: 10.5))
                        .foregroundStyle(DS.secondaryText(for: scheme))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                TextField("Screenshot", text: $store.exportConfig.filename)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(DS.cardBorder(for: scheme), lineWidth: 1))
                    .onSubmit {
                        showExportPopover = false
                        saveComposite()
                    }
            }

            Divider()

            // Real checkboxes (accent fill + checkmark)
            VStack(alignment: .leading, spacing: 6) {
                AccentCheckbox(title: "Include annotations", isOn: $persistedIncludeAnnotations)
                AccentCheckbox(title: "Strip metadata", isOn: $persistedStripMetadata)
                AccentCheckbox(title: "Convert to sRGB", isOn: $persistedConvertSRGB)
                AccentCheckbox(title: "Add border & shadow", isOn: Binding(
                    get: { store.beautify.isEnabled },
                    set: { on in store.beautify.background = on ? (BeautifyBackground.allCases.first(where: { $0 != .none }) ?? .none) : .none }
                ))
                AccentCheckbox(title: "Copy & close window", isOn: $persistedCopyAndClose)
                AccentCheckbox(title: "Reveal in Finder after save", isOn: $persistedRevealAfterSave)
            }

            Divider()

            // Action row: Copy Now (bordered secondary), Markdown/Share/Save As…, Save… (single accent)
            HStack(spacing: 6) {
                Button("Copy Now") {
                    showExportPopover = false
                    copyComposite()
                    if persistedCopyAndClose { NSApp.terminate(nil) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    showExportPopover = false
                    copyAsMarkdownLink()
                } label: {
                    Image(systemName: "link")
                        .font(.system(size: 11))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("Copy as Markdown")

                Button {
                    showExportPopover = false
                    shareComposite()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("Share")

                Spacer()

                Button("Save…") {
                    showExportPopover = false
                    saveComposite()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(14)
        .frame(width: 312)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { showExportPopover = false }
    }

    // MARK: - Text Edit Sheet

    private var textEditSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Annotation Text").font(.headline)
            TextEditor(text: $editingTextDraft)
                .font(.system(size: 14))
                .frame(width: 320, height: 90)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            HStack {
                Spacer()
                Button("Cancel") { editingTextID = nil }
                Button("Done") { commitTextEdit() }
                    .keyboardShortcut(.return, modifiers: [.command])
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }

    private func beginTextEdit(_ ann: Annotation) {
        editingTextID = ann.id
        editingTextDraft = ann.text
    }

    private func commitTextEdit() {
        if let id = editingTextID,
           let idx = store.annotations.firstIndex(where: { $0.id == id }) {
            let trimmed = editingTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            store.pushUndoSnapshot()
            store.annotations[idx].text = trimmed.isEmpty ? "Text" : trimmed
        }
        editingTextID = nil
    }

    // MARK: - Actions

    private func blurDetectedSecrets() {
        guard !detectedSensitiveRects.isEmpty else { return }
        store.pushUndoSnapshot()
        for r in detectedSensitiveRects {
            store.annotations.append(Annotation(kind: .blur, rect: r, blurMode: store.blurMode, blurScale: store.blurScale))
        }
        let c = detectedSensitiveRects.count
        detectedSensitiveRects = []
        showToast("Blurred \(c) item\(c == 1 ? "" : "s")")
    }

    private func applyCrop(_ rect: CGRect) {
        guard let cropped = AnnotationRenderer.cropImage(baseImage, to: rect) else { return }
        store.pushUndoSnapshot()
        for i in store.annotations.indices {
            store.annotations[i].rect = store.annotations[i].rect.offsetBy(dx: -rect.minX, dy: -rect.minY)
        }
        baseImage = cropped
        cropRect = nil
        store.activeTool = .select
        showToast("Cropped")
    }

    private func showToast(_ msg: String) {
        if reduceMotion {
            statusMessage = msg
        } else {
            withAnimation(.easeOut(duration: 0.15)) { statusMessage = msg }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if reduceMotion {
                if statusMessage == msg { statusMessage = nil }
            } else {
                withAnimation(.easeIn(duration: 0.2)) {
                    if statusMessage == msg { statusMessage = nil }
                }
            }
        }
    }

    private func copyComposite() {
        if AnnotationRenderer.copyToClipboard(
            baseImage: baseImage, annotations: store.annotations,
            beautify: store.beautify, scale: store.exportConfig.scale
        ) {
            store.isDirty = false
            showToast("Copied to Clipboard")
        } else {
            showToast("Copy Failed")
        }
    }

    private func copyOCRText() {
        guard let cg = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            try? handler.perform([req])
            let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            let text = lines.joined(separator: "\n")
            DispatchQueue.main.async {
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    showToast("No text found")
                } else {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                    showToast("Copied text")
                }
            }
        }
    }

    private func copyAsMarkdownLink() {
        guard let data = AnnotationRenderer.encodeData(
            baseImage: baseImage, annotations: store.annotations, beautify: store.beautify
        ) else { return }
        let name = "screenshot-\(Int(Date().timeIntervalSince1970)).png"
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
        try? data.write(to: url)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString("![Screenshot](\(url.absoluteString))", forType: .string)
        showToast("Copied Markdown link")
    }

    private func applyAutoContrastDefaultColor(at pt: CGPoint) {
        guard let cg = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let sx = max(0, min(cg.width - 1, Int((pt.x / max(baseImage.size.width, 1)) * CGFloat(cg.width))))
        let sy = max(0, min(cg.height - 1, Int((pt.y / max(baseImage.size.height, 1)) * CGFloat(cg.height))))
        guard let crop = cg.cropping(to: CGRect(x: sx, y: sy, width: 1, height: 1)) else { return }
        var px: [UInt8] = [0, 0, 0, 255]
        let cs = CGColorSpaceCreateDeviceRGB()
        if let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                               space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let lum = (0.299 * Double(px[0]) + 0.587 * Double(px[1]) + 0.114 * Double(px[2])) / 255.0
            store.strokeColor = lum < 0.42
                ? AnnotationColor(r: 1.0, g: 0.84, b: 0.04, a: 1.0)
                : AnnotationColor(r: 0.96, g: 0.24, b: 0.24, a: 1.0)
        }
    }

    private func shareComposite() {
        guard let img = AnnotationRenderer.renderComposite(
            baseImage: baseImage, annotations: store.annotations,
            beautify: store.beautify, exportScale: store.exportConfig.scale
        ), let win = NSApp.keyWindow, let content = win.contentView else { return }
        let picker = NSSharingServicePicker(items: [img])
        picker.show(relativeTo: NSRect(x: content.bounds.maxX - 120, y: content.bounds.maxY - 44, width: 1, height: 1), of: content, preferredEdge: .minY)
    }

    private func saveComposite() {
        if persistedExportDest == "clipboard" {
            copyComposite()
            if persistedCopyAndClose { NSApp.terminate(nil) }
            return
        }
        let fmt = store.exportConfig.format
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd-HHmmss"
        let baseName = store.exportConfig.filename.trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = "\(baseName.isEmpty ? "Screenshot-\(df.string(from: Date()))" : baseName).\(fmt.rawValue)"
        let anns = persistedIncludeAnnotations ? store.annotations : []

        let targetURL: URL?
        switch persistedExportDest {
        case "desktop":
            targetURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.appendingPathComponent(fileName)
        case "screenshots":
            let dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first?.appendingPathComponent("Screenshots")
            if let d = dir { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
            targetURL = dir?.appendingPathComponent(fileName)
        case "custom" where !persistedExportCustomFolder.isEmpty:
            targetURL = URL(fileURLWithPath: persistedExportCustomFolder).appendingPathComponent(fileName)
        default:
            let panel = NSSavePanel()
            panel.allowedContentTypes = fmt == .png ? [.png] : [.jpeg]
            panel.nameFieldStringValue = fileName
            targetURL = panel.runModal() == .OK ? panel.url : nil
        }

        guard let url = targetURL else { return }
        if AnnotationRenderer.saveImage(
            baseImage: baseImage, annotations: anns,
            beautify: store.beautify, format: fmt, scale: store.exportConfig.scale, to: url
        ) {
            store.isDirty = false
            lastSavedURL = url
            showToast("Saved \(url.lastPathComponent)")
            if persistedRevealAfterSave {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            if persistedCopyAndClose {
                copyComposite()
                NSApp.terminate(nil)
            }
        } else {
            showToast("Save Failed")
        }
    }

    private func autoCropBorders() {
        guard let cg = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let w = cg.width, h = cg.height
        guard w > 8, h > 8 else { return }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bgR = Int(buf[0]), bgG = Int(buf[1]), bgB = Int(buf[2])
        func isBorder(_ x: Int, _ y: Int) -> Bool {
            let i = (y * w + x) * 4
            return abs(Int(buf[i]) - bgR) <= 10 && abs(Int(buf[i + 1]) - bgG) <= 10 && abs(Int(buf[i + 2]) - bgB) <= 10
        }
        var minX = 0, maxX = w - 1, minY = 0, maxY = h - 1
        while minY < maxY && (0..<w).allSatisfy({ isBorder($0, minY) }) { minY += 1 }
        while maxY > minY && (0..<w).allSatisfy({ isBorder($0, maxY) }) { maxY -= 1 }
        while minX < maxX && (minY...maxY).allSatisfy({ isBorder(minX, $0) }) { minX += 1 }
        while maxX > minX && (minY...maxY).allSatisfy({ isBorder(maxX, $0) }) { maxX -= 1 }
        if minX == 0 && minY == 0 && maxX == w - 1 && maxY == h - 1 {
            showToast("No solid border detected")
            return
        }
        let sx = baseImage.size.width / CGFloat(w)
        let sy = baseImage.size.height / CGFloat(h)
        cropRect = CGRect(x: CGFloat(minX) * sx, y: CGFloat(minY) * sy,
                          width: CGFloat(maxX - minX + 1) * sx, height: CGFloat(maxY - minY + 1) * sy)
        showToast("Detected border — click ✓ to apply")
    }

    private func requestRecapture(mode: CaptureMode, delay: Int) {
        if store.isDirty {
            pendingActionAfterDiscard = { recapture(mode: mode, delay: delay) }
            showDiscardConfirm = true
        } else {
            recapture(mode: mode, delay: delay)
        }
    }

    private func replaceImageWithConfirm(_ img: NSImage) {
        let apply = {
            baseImage = img
            cropRect = nil
            zoomFactor = nil
            panOffset = .zero
            store.clearAll()
            store.isDirty = false
        }
        if store.isDirty {
            pendingActionAfterDiscard = apply
            showDiscardConfirm = true
        } else {
            apply()
        }
    }

    private func recapture(mode: CaptureMode, delay: Int) {
        NSApp.hide(nil)
        let wait = max(0.15, Double(delay))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            if let img = ScreenshotCapture.capture(mode: mode) {
                baseImage = img
                cropRect = nil
                zoomFactor = nil
                panOffset = .zero
                store.clearAll()
                store.isDirty = false
            }
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func pasteImageFromClipboard() {
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb) {
            replaceImageWithConfirm(img)
            showToast("Pasted Image")
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        for p in providers {
            if p.canLoadObject(ofClass: URL.self) {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url = url, let img = NSImage(contentsOf: url) {
                        DispatchQueue.main.async { replaceImageWithConfirm(img) }
                    }
                }
                return true
            }
        }
        return false
    }

    // MARK: - Keyboard Shortcuts

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            if event.keyCode == 49 { // Space for pan
                if editingTextID == nil && !(NSApp.keyWindow?.firstResponder is NSTextView) {
                    isSpacePressed = (event.type == .keyDown)
                    return nil
                }
            }
            if event.keyCode == 42 { // Hold \ to compare original
                if editingTextID == nil && !widthFieldFocused && !(NSApp.keyWindow?.firstResponder is NSTextView) {
                    isComparingOriginal = (event.type == .keyDown)
                    return nil
                }
            }
            guard event.type == .keyDown else { return event }
            if editingTextID != nil || widthFieldFocused { return event }
            if NSApp.keyWindow?.firstResponder is NSTextView { return event }

            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if mods == [.command] {
                switch chars {
                case "z": store.undo(); return nil
                case "c": copyComposite(); return nil
                case "v": pasteImageFromClipboard(); return nil
                case "s": saveComposite(); return nil
                case "d": _ = store.duplicateSelected(); return nil
                case "]": store.bringToFront(); return nil
                case "[": store.sendToBack(); return nil
                case "=", "+": zoomFactor = min(4.0, (zoomFactor ?? lastFitScale) + 0.25); return nil
                case "-": zoomFactor = max(0.25, (zoomFactor ?? lastFitScale) - 0.25); return nil
                case "0": zoomFactor = nil; panOffset = .zero; return nil
                case "1": zoomFactor = 1.0; panOffset = .zero; return nil
                default: break
                }
            } else if mods == [.command, .shift] {
                switch chars {
                case "z": store.redo(); return nil
                case "x": requestRecapture(mode: .region, delay: 0); return nil
                default: break
                }
            } else if mods.isEmpty || mods == [.shift] {
                let step: CGFloat = mods == [.shift] ? 10 : 1
                switch event.keyCode {
                case 51, 117:
                    if !store.selectedIDs.isEmpty { store.deleteSelected(); return nil }
                case 36: // Return
                    if store.activeTool == .step {
                        store.activeTool = .select
                        return nil
                    }
                case 53: // Esc
                    if cropRect != nil { cropRect = nil; return nil }
                    if store.activeTool == .step {
                        store.activeTool = .select
                        store.select(nil)
                        return nil
                    }
                    if !store.selectedIDs.isEmpty { store.select(nil); return nil }
                case 123:
                    if !store.selectedIDs.isEmpty { store.nudgeSelected(dx: -step, dy: 0); return nil }
                case 124:
                    if !store.selectedIDs.isEmpty { store.nudgeSelected(dx: step, dy: 0); return nil }
                case 125:
                    if !store.selectedIDs.isEmpty { store.nudgeSelected(dx: 0, dy: step); return nil }
                case 126:
                    if !store.selectedIDs.isEmpty { store.nudgeSelected(dx: 0, dy: -step); return nil }
                default:
                    if mods.isEmpty {
                        switch chars {
                        case "v": store.activeTool = .select; return nil
                        case "a": store.activeTool = .arrow; return nil
                        case "r": store.activeTool = .rectangle; return nil
                        case "o": store.activeTool = .ellipse; return nil
                        case "l": store.activeTool = .line; return nil
                        case "p": store.activeTool = .freehand; return nil
                        case "h": store.activeTool = .highlighter; return nil
                        case "t": store.activeTool = .text; return nil
                        case "n": store.activeTool = .step; return nil
                        case "b": store.activeTool = .blur; return nil
                        case "c": store.activeTool = .crop; return nil
                        case "s": store.activeTool = .spotlight; return nil
                        default: break
                        }
                    }
                }
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

// MARK: - Interactive Canvas

private struct ScreenshotCanvasView: View {
    let baseImage: NSImage
    @ObservedObject var store: AnnotationStore
    let scale: CGFloat
    let isSpacePanning: Bool
    let isComparingOriginal: Bool
    @Binding var panOffset: CGSize
    @Binding var cropRect: CGRect?
    let cropAspect: CropAspect
    @Binding var cursorImgPoint: CGPoint?
    let onEditText: (Annotation) -> Void

    private enum DragMode {
        case none
        case panning(startPan: CGSize, startLoc: CGPoint)
        case moving(origRects: [UUID: CGRect], startImg: CGPoint)
        case resizing(id: UUID, handle: ResizeHandle, origRect: CGRect, origRotation: CGFloat)
        case rotating(id: UUID, center: CGPoint, startAngle: CGFloat, origRotation: CGFloat)
        case creating(id: UUID, startImg: CGPoint, rawPoints: [CGPoint])
        case pendingStep(startImg: CGPoint, startRaw: CGPoint, currentImg: CGPoint, currentRaw: CGPoint)
        case pullingStepTail(id: UUID)
        case cropping(startImg: CGPoint)
    }

    @State private var dragMode: DragMode = .none
    @State private var activeRotationDeg: Int? = nil

    private var rotateHandleOffsetImg: CGFloat { 26 / max(scale, 0.2) }
    private var handleHitRadiusImg: CGFloat { 10 / max(scale, 0.2) }
    private var bodyHitToleranceImg: CGFloat { 8 / max(scale, 0.2) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(nsImage: baseImage)
                .resizable()
                .interpolation(.high)
                .frame(width: baseImage.size.width * scale, height: baseImage.size.height * scale)

            Canvas { context, size in
                if !isComparingOriginal {
                    context.withCGContext { cg in
                        cg.saveGState()
                        cg.scaleBy(x: scale, y: scale)
                        for ann in store.annotations where !ann.isHidden {
                            AnnotationRenderer.draw(ann, in: cg, baseImage: baseImage)
                        }
                        cg.restoreGState()
                    }
                }

                for ann in store.annotations where store.selectedIDs.contains(ann.id) {
                    drawSelectionOverlay(ann, showHandles: store.selectedIDs.count == 1, in: &context)
                }

                if let crop = cropRect {
                    drawCropOverlay(crop, canvasSize: size, in: &context)
                }
            }
            .allowsHitTesting(false)

            if let deg = activeRotationDeg, let sel = store.selectedAnnotation {
                let knob = sel.handlePosition(.rotate, rotateOffset: rotateHandleOffsetImg)
                Text("\(deg)°")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor))
                    .position(x: knob.x * scale, y: max(14, knob.y * scale - 20))
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let loc):
                cursorImgPoint = CGPoint(x: loc.x / scale, y: loc.y / scale)
                updateCursor(hovering: true)
            case .ended:
                cursorImgPoint = nil
                updateCursor(hovering: false)
            }
        }
        .overlay {
            if let pt = cursorImgPoint,
               store.activeTool == .freehand || store.activeTool == .highlighter {
                let d = max(6, (store.activeTool == .highlighter ? store.strokeWidth * 3.2 : store.strokeWidth) * scale)
                Circle()
                    .stroke(store.strokeColor.swiftUIColor.opacity(0.85), lineWidth: 1.25)
                    .frame(width: d, height: d)
                    .position(x: pt.x * scale, y: pt.y * scale)
                    .allowsHitTesting(false)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    let imgPt = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                    cursorImgPoint = imgPt
                    if case .none = dragMode {
                        beginDrag(at: imgPt, rawLoc: value.location)
                    } else {
                        updateDrag(to: imgPt, rawLoc: value.location)
                    }
                }
                .onEnded { _ in
                    endDrag()
                }
        )
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                if let sel = store.selectedAnnotation, sel.kind == .text {
                    onEditText(sel)
                }
            }
        )
    }

    private func drawCropOverlay(_ rect: CGRect, canvasSize: CGSize, in context: inout GraphicsContext) {
        let scaled = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
        var dim = Path(CGRect(origin: .zero, size: canvasSize))
        dim.addRect(scaled)
        context.fill(dim, with: .color(Color.black.opacity(0.45)), style: FillStyle(eoFill: true))
        context.stroke(Path(scaled), with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
    }

    private func drawSelectionOverlay(_ ann: Annotation, showHandles: Bool, in context: inout GraphicsContext) {
        let s = scale
        let corners = [
            ann.toWorld(CGPoint(x: ann.rect.minX, y: ann.rect.minY)),
            ann.toWorld(CGPoint(x: ann.rect.maxX, y: ann.rect.minY)),
            ann.toWorld(CGPoint(x: ann.rect.maxX, y: ann.rect.maxY)),
            ann.toWorld(CGPoint(x: ann.rect.minX, y: ann.rect.maxY))
        ].map { CGPoint(x: $0.x * s, y: $0.y * s) }

        var box = Path()
        box.move(to: corners[0])
        box.addLine(to: corners[1])
        box.addLine(to: corners[2])
        box.addLine(to: corners[3])
        box.closeSubpath()

        context.stroke(box, with: .color(Color.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
        guard showHandles else { return }

        let topMid = ann.toWorld(CGPoint(x: ann.rect.midX, y: ann.rect.minY))
        let rotKnob = ann.handlePosition(.rotate, rotateOffset: rotateHandleOffsetImg)
        var stem = Path()
        stem.move(to: CGPoint(x: topMid.x * s, y: topMid.y * s))
        stem.addLine(to: CGPoint(x: rotKnob.x * s, y: rotKnob.y * s))
        context.stroke(stem, with: .color(Color.accentColor), lineWidth: 1.5)

        for handle in ResizeHandle.allCases {
            let p = ann.handlePosition(handle, rotateOffset: rotateHandleOffsetImg)
            let pt = CGPoint(x: p.x * s, y: p.y * s)
            let r: CGFloat = (handle == .rotate) ? 5.5 : 4.5
            let circle = Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
            context.fill(circle, with: .color(.white))
            context.stroke(circle, with: .color(Color.accentColor), lineWidth: 1.75)
        }
    }

    private func beginDrag(at pt: CGPoint, rawLoc: CGPoint) {
        if isSpacePanning {
            dragMode = .panning(startPan: panOffset, startLoc: rawLoc)
            return
        }

        if store.activeTool == .crop {
            store.select(nil)
            cropRect = CGRect(origin: pt, size: .zero)
            dragMode = .cropping(startImg: pt)
            return
        }

        if store.selectedIDs.count == 1,
           let sel = store.selectedAnnotation,
           let handle = sel.hitTestHandle(pt, handleRadius: handleHitRadiusImg, rotateOffset: rotateHandleOffsetImg) {
            store.beginInteractiveEdit()
            if handle == .rotate {
                let startAngle = atan2(pt.y - sel.center.y, pt.x - sel.center.x)
                dragMode = .rotating(id: sel.id, center: sel.center, startAngle: startAngle, origRotation: sel.rotation)
            } else {
                dragMode = .resizing(id: sel.id, handle: handle, origRect: sel.rect, origRotation: sel.rotation)
            }
            return
        }

        if let hitID = store.hitTestAnnotation(at: pt, tolerance: bodyHitToleranceImg) {
            let shiftHeld = NSEvent.modifierFlags.contains(.shift)
            let optionHeld = NSEvent.modifierFlags.contains(.option)

            if shiftHeld {
                store.select(hitID, additive: true)
            } else if !store.selectedIDs.contains(hitID) {
                store.select(hitID)
            }

            if optionHeld {
                if let ann = store.annotations.first(where: { $0.id == hitID }), ann.kind == .step {
                    store.beginInteractiveEdit()
                    dragMode = .pullingStepTail(id: hitID)
                    return
                }
                _ = store.duplicateSelected(offset: 0)
            }

            store.beginInteractiveEdit()
            var origRects: [UUID: CGRect] = [:]
            for ann in store.annotations where store.selectedIDs.contains(ann.id) {
                origRects[ann.id] = ann.rect
            }
            dragMode = .moving(origRects: origRects, startImg: pt)
            return
        }

        store.select(nil)
        guard store.activeTool != .select else { return }

        store.beginInteractiveEdit()
        let kind: AnnotationKind
        switch store.activeTool {
        case .select, .crop: return
        case .arrow: kind = .arrow
        case .rectangle: kind = .rectangle
        case .ellipse: kind = .ellipse
        case .line: kind = .line
        case .freehand: kind = .freehand
        case .highlighter: kind = .highlighter
        case .text: kind = .text
        case .step: kind = .step
        case .blur: kind = .blur
        case .spotlight: kind = .spotlight
        }

        var ann = Annotation(
            kind: kind,
            rect: CGRect(x: pt.x, y: pt.y, width: 1, height: 1),
            strokeColor: store.strokeColor,
            fillColor: store.fillColor,
            hasFill: store.hasFill,
            strokeWidth: store.strokeWidth,
            strokeStyle: store.strokeStyle,
            arrowHeadStyle: store.arrowHeadStyle,
            cornerRadius: store.cornerRadius,
            text: "Text",
            fontSize: store.fontSize,
            fontStyle: store.fontStyle,
            isBold: store.isBold,
            isItalic: store.isItalic,
            textAlignment: store.textAlignment,
            opacity: kind == .highlighter ? store.highlightOpacity : store.penOpacity,
            stepNumber: store.nextStepCounter,
            blurMode: store.blurMode,
            blurScale: store.blurScale
        )

        if kind == .text {
            ann.rect = CGRect(x: pt.x, y: pt.y, width: 180, height: max(40, store.fontSize * 1.6))
            store.annotations.append(ann)
            store.select(ann.id)
            store.commitInteractiveEdit()
            dragMode = .none
            onEditText(ann)
            return
        }

        if kind == .step {
            // Place on click only (mouse-up with movement < 3px), or pull tail on drag.
            // Fixed marker size from slider, scaled to image resolution; never derived from drag distance.
            dragMode = .pendingStep(startImg: pt, startRaw: rawLoc, currentImg: pt, currentRaw: rawLoc)
            return
        }

        if kind == .freehand || kind == .highlighter {
            ann.normPoints = [CGPoint(x: 0.5, y: 0.5)]
        }

        store.annotations.append(ann)
        store.select(ann.id)
        dragMode = .creating(id: ann.id, startImg: pt, rawPoints: [pt])
    }

    private func updateDrag(to pt: CGPoint, rawLoc: CGPoint) {
        switch dragMode {
        case .none:
            break

        case .panning(let startPan, let startLoc):
            panOffset = CGSize(
                width: startPan.width + (rawLoc.x - startLoc.x),
                height: startPan.height + (rawLoc.y - startLoc.y)
            )

        case .cropping(let startImg):
            let cx = max(0, min(baseImage.size.width, pt.x))
            let cy = max(0, min(baseImage.size.height, pt.y))
            let w = abs(cx - startImg.x)
            var h = abs(cy - startImg.y)
            if let r = cropAspect.ratio {
                h = w / r
            }
            let minX = cx >= startImg.x ? startImg.x : startImg.x - w
            let minY = cy >= startImg.y ? startImg.y : startImg.y - h
            cropRect = CGRect(x: max(0, minX), y: max(0, minY), width: w, height: h)

        case .moving(let origRects, let startImg):
            let dx = pt.x - startImg.x
            let dy = pt.y - startImg.y
            for idx in store.annotations.indices {
                if let orig = origRects[store.annotations[idx].id] {
                    store.annotations[idx].rect = orig.offsetBy(dx: dx, dy: dy)
                }
            }

        case .rotating(let id, let center, let startAngle, let origRotation):
            guard let idx = store.annotations.firstIndex(where: { $0.id == id }) else { return }
            let curAngle = atan2(pt.y - center.y, pt.x - center.x)
            var next = origRotation + (curAngle - startAngle)
            if NSEvent.modifierFlags.contains(.shift) {
                let step = CGFloat.pi / 12
                next = (next / step).rounded() * step
            }
            store.annotations[idx].rotation = next
            activeRotationDeg = Int((next * 180 / .pi).rounded())

        case .resizing(let id, let handle, let origRect, let origRotation):
            guard let idx = store.annotations.firstIndex(where: { $0.id == id }) else { return }
            let c = CGPoint(x: origRect.midX, y: origRect.midY)
            let dx = pt.x - c.x
            let dy = pt.y - c.y
            let cosA = cos(-origRotation)
            let sinA = sin(-origRotation)
            let localPt = CGPoint(x: c.x + dx * cosA - dy * sinA, y: c.y + dx * sinA + dy * cosA)

            var minX = origRect.minX, maxX = origRect.maxX
            var minY = origRect.minY, maxY = origRect.maxY
            let minDim: CGFloat = 12

            switch handle {
            case .topLeft:     minX = min(localPt.x, maxX - minDim); minY = min(localPt.y, maxY - minDim)
            case .top:         minY = min(localPt.y, maxY - minDim)
            case .topRight:    maxX = max(localPt.x, minX + minDim); minY = min(localPt.y, maxY - minDim)
            case .left:        minX = min(localPt.x, maxX - minDim)
            case .right:       maxX = max(localPt.x, minX + minDim)
            case .bottomLeft:  minX = min(localPt.x, maxX - minDim); maxY = max(localPt.y, minY + minDim)
            case .bottom:      maxY = max(localPt.y, minY + minDim)
            case .bottomRight: maxX = max(localPt.x, minX + minDim); maxY = max(localPt.y, minY + minDim)
            case .rotate:      break
            }

            let newLocalRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            let dcx = newLocalRect.midX - origRect.midX
            let dcy = newLocalRect.midY - origRect.midY
            let cosW = cos(origRotation)
            let sinW = sin(origRotation)
            let worldCenter = CGPoint(
                x: origRect.midX + dcx * cosW - dcy * sinW,
                y: origRect.midY + dcx * sinW + dcy * cosW
            )
            store.annotations[idx].rect = CGRect(
                x: worldCenter.x - newLocalRect.width / 2,
                y: worldCenter.y - newLocalRect.height / 2,
                width: newLocalRect.width,
                height: newLocalRect.height
            )

        case .pendingStep(let startImg, let startRaw, _, _):
            dragMode = .pendingStep(startImg: startImg, startRaw: startRaw, currentImg: pt, currentRaw: rawLoc)

        case .pullingStepTail(let id):
            if let idx = store.annotations.firstIndex(where: { $0.id == id }) {
                store.annotations[idx].stepTailPoint = pt
            }

        case .creating(let id, let startImg, var rawPoints):
            guard let idx = store.annotations.firstIndex(where: { $0.id == id }) else { return }
            let kind = store.annotations[idx].kind
            if kind == .freehand || kind == .highlighter {
                if let last = rawPoints.last, hypot(pt.x - last.x, pt.y - last.y) >= 2 {
                    rawPoints.append(pt)
                    dragMode = .creating(id: id, startImg: startImg, rawPoints: rawPoints)
                    let xs = rawPoints.map(\.x), ys = rawPoints.map(\.y)
                    let minX = xs.min() ?? pt.x, maxX = xs.max() ?? pt.x
                    let minY = ys.min() ?? pt.y, maxY = ys.max() ?? pt.y
                    let w = max(maxX - minX, 2), h = max(maxY - minY, 2)
                    store.annotations[idx].rect = CGRect(x: minX, y: minY, width: w, height: h)
                    store.annotations[idx].normPoints = rawPoints.map {
                        CGPoint(x: ($0.x - minX) / w, y: ($0.y - minY) / h)
                    }
                }
            } else {
                let minX = min(startImg.x, pt.x), minY = min(startImg.y, pt.y)
                let w = max(abs(pt.x - startImg.x), 2), h = max(abs(pt.y - startImg.y), 2)
                store.annotations[idx].rect = CGRect(x: minX, y: minY, width: w, height: h)
                if kind == .arrow || kind == .line {
                    store.annotations[idx].startNorm = CGPoint(x: (startImg.x - minX) / w, y: (startImg.y - minY) / h)
                    store.annotations[idx].endNorm = CGPoint(x: (pt.x - minX) / w, y: (pt.y - minY) / h)
                }
            }
        }
    }

    private func endDrag() {
        if case .pendingStep(let startImg, let startRaw, let currentImg, let currentRaw) = dragMode {
            let screenDist = hypot(currentRaw.x - startRaw.x, currentRaw.y - startRaw.y)
            var placePt = startImg
            if store.stepSnapToUI {
                var bestDist: CGFloat = 28
                for r in store.detectedUIRects {
                    let c = CGPoint(x: r.midX, y: r.midY)
                    let d = hypot(placePt.x - c.x, placePt.y - c.y)
                    if d < bestDist {
                        bestDist = d
                        placePt = c
                    }
                }
            }
            let side = store.resolvedStepDiameter(for: baseImage.size)
            let tail: CGPoint? = screenDist >= 3.0 ? currentImg : nil
            let ann = Annotation(
                kind: .step,
                rect: CGRect(x: placePt.x - side / 2, y: placePt.y - side / 2, width: side, height: side),
                strokeColor: store.strokeColor,
                fillColor: store.fillColor,
                hasFill: store.hasFill,
                strokeWidth: store.strokeWidth,
                stepNumber: store.nextStepCounter,
                stepStyle: store.stepStyle,
                stepFormat: store.stepFormat,
                stepSequence: store.stepSequence,
                stepTailPoint: tail
            )
            store.annotations.append(ann)
            store.renumberSteps()
            store.select(ann.id)
            store.commitInteractiveEdit()
            dragMode = .none
            return
        }
        if case .creating(let id, _, _) = dragMode,
           let idx = store.annotations.firstIndex(where: { $0.id == id }) {
            let r = store.annotations[idx].rect
            if r.width < 4 && r.height < 4 {
                store.annotations.remove(at: idx)
                store.select(nil)
            }
        }
        activeRotationDeg = nil
        dragMode = .none
        store.commitInteractiveEdit()
    }

    private func updateCursor(hovering: Bool) {
        if !hovering {
            NSCursor.arrow.set()
            return
        }
        if isSpacePanning {
            NSCursor.openHand.set()
            return
        }
        switch store.activeTool {
        case .select: NSCursor.arrow.set()
        case .text: NSCursor.iBeam.set()
        default: NSCursor.crosshair.set()
        }
    }
}

private struct BorderlessHoverButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Capsule().fill(
                    configuration.isPressed
                        ? Color.primary.opacity(0.14)
                        : (isHovered ? Color.primary.opacity(0.08) : Color.clear)
                )
            )
            .onHover { isHovered = $0 }
    }
}

private struct CompactSlider: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    var onEditingChanged: (Bool) -> Void = { _ in }
    @State private var isDragging = false
    @State private var isHovered = false

    var body: some View {
        GeometryReader { geo in
            let knobSize: CGFloat = 14
            let trackW = max(1, geo.size.width - knobSize)
            let span = max(0.0001, range.upperBound - range.lowerBound)
            let norm = max(0, min(1, (value - range.lowerBound) / span))
            let knobX = norm * trackW

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.30))
                    .frame(height: 4)
                    .padding(.horizontal, knobSize / 2)

                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(4, knobX + knobSize / 2), height: 4)
                    .padding(.leading, knobSize / 2)

                Circle()
                    .fill(Color.white)
                    .overlay(Circle().stroke(Color.black.opacity(0.22), lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.24), radius: 1.5, y: 0.5)
                    .frame(width: knobSize, height: knobSize)
                    .offset(x: knobX)
                    .overlay(alignment: .top) {
                        if isHovered || isDragging {
                            Text(range.upperBound <= 1.0 ? "\(Int((value * 100).rounded()))%" : "\(Int(value.rounded()))")
                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.black.opacity(0.78)))
                                .fixedSize()
                                .offset(y: -18)
                                .allowsHitTesting(false)
                        }
                    }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                        }
                        let pct = max(0, min(1, (drag.location.x - knobSize / 2) / trackW))
                        value = range.lowerBound + pct * span
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: 18)
    }
}

private struct ExportSegmentedControl: View {
    let options: [(String, String)]
    @Binding var selection: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let isSelected = selection == value
                Button { selection = value } label: {
                    Text(title)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(DS.cardBorder(for: scheme), lineWidth: 0.75))
    }
}

private struct AccentCheckbox: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isOn ? Color.accentColor : Color.primary.opacity(0.06))
                        .frame(width: 15, height: 15)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(isOn ? Color.accentColor : DS.cardBorder(for: scheme), lineWidth: 1)
                        )
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.primary)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
