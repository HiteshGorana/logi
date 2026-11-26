import AppKit
import CoreGraphics
import SwiftUI

struct ScreenshotOverlayView: View {
    let frozenImage: NSImage
    let frozenCG: CGImage
    let displayID: CGDirectDisplayID
    let screenSize: CGSize
    let snapWindows: [SnapWindowInfo]
    let onDismiss: () -> Void
    let onPin: (NSImage) -> Void
    let onOpenInEditor: (NSImage) -> Void
    let onRecaptureWithDelay: (Int) -> Void

    @StateObject private var store = AnnotationStore()
    @ObservedObject private var prefs = ScreenshotPreferences.shared
    @ObservedObject private var history = CaptureHistoryStore.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var detectedSensitiveRects: [CGRect] = []
    @State private var quickModeTimer: DispatchWorkItem? = nil
    @State private var showHistoryDrawer: Bool = false
    @State private var historyQuery: String = ""
    @State private var historyFavOnly: Bool = false
    @State private var showSecretWarning: Bool = false
    @State private var pendingSaveRect: CGRect? = nil

    // Selection state
    @State private var selectionRect: CGRect? = nil
    @State private var isCreatingSelection: Bool = false
    @State private var hoveredWindow: SnapWindowInfo? = nil
    @State private var cursorPoint: CGPoint? = nil
    @State private var snapGuideX: CGFloat? = nil
    @State private var snapGuideY: CGFloat? = nil

    // Floating UI state
    @State private var showToolSettingsSheet: Bool = false
    @State private var saveFolderURL: URL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        ?? FileManager.default.homeDirectoryForCurrentUser
    @State private var toastMessage: String? = nil
    @State private var editingTextID: UUID? = nil
    @State private var editingTextDraft: String = ""
    @State private var keyMonitor: Any? = nil

    // Width field focus (never auto-focuses)
    @FocusState private var widthFieldFocused: Bool
    @State private var widthFieldText: String = "4"

    // Drag state
    private enum OverlayDrag {
        case none
        case creatingSelection(start: CGPoint)
        case movingSelection(orig: CGRect, start: CGPoint)
        case resizingSelection(handle: ResizeHandle, orig: CGRect)
        case movingAnnotation(origRects: [UUID: CGRect], start: CGPoint)
        case resizingAnnotation(id: UUID, handle: ResizeHandle, origRect: CGRect, origRot: CGFloat)
        case rotatingAnnotation(id: UUID, center: CGPoint, startAngle: CGFloat, origRot: CGFloat)
        case creatingAnnotation(id: UUID, start: CGPoint, rawPoints: [CGPoint])
    }
    @State private var dragMode: OverlayDrag = .none
    @State private var hoveredTool: AnnotationTool? = nil
    @State private var hoveredSwatch: String? = nil

    private let dockTools: [[AnnotationTool]] = [
        [.select],
        [.arrow, .line, .rectangle, .ellipse],
        [.freehand, .highlighter, .text],
        [.step, .blur, .spotlight]
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Frozen display image
            Image(nsImage: frozenImage)
                .resizable()
                .frame(width: screenSize.width, height: screenSize.height)

            // Dim overlay (~40%) + selection cutout + annotations + handles + snap guides
            Canvas { ctx, size in
                let fullRect = CGRect(origin: .zero, size: size)
                if let sel = selectionRect {
                    var dim = Path(fullRect)
                    dim.addRect(sel)
                    ctx.fill(dim, with: .color(Color.black.opacity(0.45)), style: FillStyle(eoFill: true))

                    // Render annotations clipped to selection
                    ctx.drawLayer { layerCtx in
                        layerCtx.clip(to: Path(sel))
                        layerCtx.withCGContext { cg in
                            for ann in store.annotations {
                                AnnotationRenderer.draw(ann, in: cg, baseImage: frozenImage)
                            }
                        }
                    }

                    // 1px black 30% outer stroke + 1.5px accent outline
                    ctx.stroke(Path(sel.insetBy(dx: -1.0, dy: -1.0)), with: .color(Color.black.opacity(0.30)), lineWidth: 1.0)
                    ctx.stroke(Path(sel), with: .color(Color.accentColor), lineWidth: 1.5)

                    // 8 round 10pt white selection handles with shadow
                    for h in selectionHandles {
                        let p = selectionHandlePoint(h, in: sel)
                        let r: CGFloat = 5
                        let circle = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
                        ctx.drawLayer { shCtx in
                            shCtx.addFilter(.shadow(color: .black.opacity(0.35), radius: 3, y: 1))
                            shCtx.fill(circle, with: .color(.white))
                        }
                        ctx.stroke(circle, with: .color(Color.black.opacity(0.20)), lineWidth: 0.75)
                    }

                    // Selected annotation handles
                    for ann in store.annotations where store.selectedIDs.contains(ann.id) {
                        drawAnnotationSelection(ann, showHandles: store.selectedIDs.count == 1, in: &ctx)
                    }
                } else {
                    ctx.fill(Path(fullRect), with: .color(Color.black.opacity(0.45)))
                    if let hw = hoveredWindow {
                        ctx.fill(Path(hw.frame), with: .color(Color.accentColor.opacity(0.14)))
                        ctx.stroke(Path(hw.frame), with: .color(Color.accentColor), lineWidth: 2)
                    }
                }

                // Snap guides
                if let gx = snapGuideX {
                    var p = Path()
                    p.move(to: CGPoint(x: gx, y: 0))
                    p.addLine(to: CGPoint(x: gx, y: size.height))
                    ctx.stroke(p, with: .color(Color.accentColor.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                if let gy = snapGuideY {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: gy))
                    p.addLine(to: CGPoint(x: size.width, y: gy))
                    ctx.stroke(p, with: .color(Color.accentColor.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .allowsHitTesting(false)

            // Interactive gesture layer
            Color.clear
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt):
                        cursorPoint = pt
                        if selectionRect == nil {
                            hoveredWindow = snapWindows.first(where: { $0.frame.contains(pt) })
                        }
                        NSCursor.crosshair.set()
                    case .ended:
                        cursorPoint = nil
                        NSCursor.arrow.set()
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { val in
                            cursorPoint = val.location
                            if case .none = dragMode {
                                beginDrag(at: val.location)
                            } else {
                                updateDrag(to: val.location)
                            }
                        }
                        .onEnded { _ in endDrag() }
                )

            // Stroke-width + color cursor ring when drawing inside selection
            if let pt = cursorPoint, let sel = selectionRect, sel.contains(pt),
               store.activeTool != .select {
                let d = max(8, store.activeTool == .highlighter ? store.strokeWidth * 3.0 : store.strokeWidth)
                Circle()
                    .stroke(store.strokeColor.swiftUIColor.opacity(0.9), lineWidth: 1.5)
                    .frame(width: d, height: d)
                    .position(x: pt.x, y: pt.y)
                    .allowsHitTesting(false)
            }

            // Pixel Loupe during selection
            if (selectionRect == nil || isCreatingSelection), let pt = cursorPoint {
                pixelLoupe(at: pt)
                    .position(
                        x: pt.x + 84 < screenSize.width ? pt.x + 76 : pt.x - 76,
                        y: pt.y + 84 < screenSize.height ? pt.y + 76 : pt.y - 76
                    )
                    .allowsHitTesting(false)
            }

            // Size chip 8pt above top-left (flips inside if no room); shows "W × H" and x,y while dragging
            if let sel = selectionRect {
                let draggingSel: Bool = {
                    switch dragMode {
                    case .creatingSelection, .movingSelection, .resizingSelection: return true
                    default: return false
                    }
                }()
                let chipLabel = draggingSel
                    ? "\(Int(sel.width.rounded())) × \(Int(sel.height.rounded()))  \(Int(sel.minX.rounded())), \(Int(sel.minY.rounded()))"
                    : "\(Int(sel.width.rounded())) × \(Int(sel.height.rounded()))"
                let chipH: CGFloat = 22
                let flipInside = sel.minY < (chipH + 12)
                let chipY = flipInside ? (sel.minY + 8 + chipH / 2) : (sel.minY - 8 - chipH / 2)
                let chipW: CGFloat = draggingSel ? 132 : 82
                Text(chipLabel)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: chipH)
                    .background(
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay(Capsule().fill(Color.black.opacity(0.32)))
                    )
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 2)
                    .position(x: max(chipW / 2 + 6, min(screenSize.width - chipW / 2 - 6, sel.minX + chipW / 2)), y: chipY)
                    .allowsHitTesting(false)
            }

            // Floating Tool Dock + Style Capsule + Action Rail (once selection exists & not dragging it)
            if let sel = selectionRect, !isCreatingSelection {
                floatingControls(for: sel)
            }

            // Slim edge handle for Tool Settings side sheet
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button {
                        if reduceMotion { showToolSettingsSheet.toggle() }
                        else { withAnimation(.easeOut(duration: 0.18)) { showToolSettingsSheet.toggle() } }
                    } label: {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .frame(width: 6, height: 54)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Tool Settings")
                    .accessibilityLabel("Toggle Tool Settings")
                }
                Spacer()
            }

            // Translucent Tool Settings side sheet
            if showToolSettingsSheet {
                HStack {
                    Spacer()
                    toolSettingsSideSheet
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }

            // OCR Sensitive Items banner ("N sensitive items found. Blur all?")
            if !detectedSensitiveRects.isEmpty {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.shield.fill")
                            .foregroundStyle(.yellow)
                        Text("\(detectedSensitiveRects.count) sensitive item\(detectedSensitiveRects.count == 1 ? "" : "s") found.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                        Button("Blur all?") {
                            blurDetectedSecrets()
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor))
                        .buttonStyle(.plain)

                        Button { detectedSensitiveRects = [] } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay(Capsule().fill(Color.black.opacity(0.45)))
                    )
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
                    .padding(.top, 20)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }

            // History Drawer (left side)
            if showHistoryDrawer {
                HStack {
                    historyDrawerView
                        .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                    Spacer()
                }
            }

            // Toast pill
            if let msg = toastMessage {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(msg)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.black.opacity(0.80)))
                            .padding(.bottom, 32)
                        Spacer()
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: screenSize.width, height: screenSize.height)
        .sheet(isPresented: Binding(
            get: { editingTextID != nil },
            set: { if !$0 { commitTextEdit() } }
        )) {
            textEditSheet
        }
        .alert("Sensitive data detected", isPresented: $showSecretWarning) {
            Button("Blur All & Save") {
                blurDetectedSecrets()
                if let r = pendingSaveRect { saveCropped(sel: r, force: true) }
            }
            Button("Save Anyway", role: .destructive) {
                if let r = pendingSaveRect { saveCropped(sel: r, force: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(detectedSensitiveRects.count) sensitive item(s) detected in this capture.")
        }
        .onChange(of: store.strokeWidth) { newVal in
            if !widthFieldFocused { widthFieldText = "\(Int(newVal.rounded()))" }
        }
        .onChange(of: widthFieldFocused) { focused in
            if !focused { commitWidthField() }
        }
        .onAppear {
            store.activeTool = .select
            widthFieldFocused = false
            widthFieldText = "\(Int(store.strokeWidth.rounded()))"
            installKeyMonitor()
        }
        .onDisappear { removeKeyMonitor() }
    }

    // MARK: - Floating Dock, Style Capsule & Action Rail

    @ViewBuilder
    private func floatingControls(for sel: CGRect) -> some View {
        let dockHeight: CGFloat = 42
        let showStyle = store.activeTool != .select || store.selectedAnnotation != nil
        let spaceBelow = screenSize.height - sel.maxY
        let placeBelow = spaceBelow >= 56
        let dockY = placeBelow
            ? min(screenSize.height - dockHeight / 2 - 8, sel.maxY + 12 + dockHeight / 2)
            : max(dockHeight / 2 + 8, sel.minY - 12 - dockHeight / 2)
        let styleY = placeBelow
            ? min(screenSize.height - 26, dockY + dockHeight / 2 + 26)
            : max(26, dockY - dockHeight / 2 - 26)
        let centerX = max(250, min(screenSize.width - 250, sel.midX))

        // Tool Dock: 12pt below selection (flips above if <56pt), dark adaptive blur, 8pt group gaps
        HStack(spacing: 8) {
            ForEach(Array(dockTools.enumerated()), id: \.offset) { _, group in
                HStack(spacing: 2) {
                    ForEach(group) { tool in
                        dockToolButton(tool)
                    }
                }
            }
            HStack(spacing: 2) {
                Button { store.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(store.canUndo ? 0.85 : 0.35))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(!store.canUndo)
                .help("Undo (⌘Z)")

                Button { store.redo() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(store.canRedo ? 0.85 : 0.35))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(!store.canRedo)
                .help("Redo (⇧⌘Z)")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: dockHeight)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color.black.opacity(0.32)))
        )
        .shadow(color: .black.opacity(0.30), radius: 14, y: 4)
        .position(x: centerX, y: dockY)

        if showStyle {
            styleCapsule
                .position(x: centerX, y: styleY)
        }

        // Action Rail: 12pt offset from selection edge; slides along edge if handle would overlap
        let railW: CGFloat = 48
        let railH: CGFloat = 266
        let railOnRight = (screenSize.width - sel.maxX) >= (12 + railW + 8)
        let railX = railOnRight
            ? min(screenSize.width - railW / 2 - 8, sel.maxX + 12 + railW / 2)
            : max(railW / 2 + 8, sel.minX - 12 - railW / 2)
        // Slide along edge so top/bottom handles don't collide with rail ends
        let preferredRailY = sel.height < railH ? (sel.minY + railH / 2) : sel.midY
        let railY = max(railH / 2 + 12, min(screenSize.height - railH / 2 - 12, preferredRailY))

        VStack(spacing: 6) {
            railButton(icon: "pencil.and.outline", help: "Open in Editor") {
                if let img = renderCroppedComposite(for: sel) { onOpenInEditor(img) }
            }
            railButton(icon: "pin", help: "Pin Floating Image") {
                if let img = renderCroppedComposite(for: sel) { onPin(img) }
            }
            railButton(icon: "doc.on.doc", help: "Copy (Return)") {
                copyAndClose(sel: sel)
            }
            Button { saveCropped(sel: sel) } label: {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.accentColor))
            }
            .buttonStyle(.plain)
            .help("Save (⌘S)")
            .accessibilityLabel("Save")

            railButton(icon: "xmark", help: "Close (Esc)") { onDismiss() }

            Menu {
                Button("Share…") { shareCropped(sel: sel) }
                Button("Beautify Settings") { showToolSettingsSheet = true }
                Divider()
                Button("Smart Redact (OCR)") { runSmartRedact(in: sel) }
                Button("Scrolling Capture") { runScrollingCapture(sel: sel) }
                Button("Record 3s GIF") { runGIFCapture(sel: sel) }
                Button("History Drawer") { showHistoryDrawer.toggle() }
                if let last = ScreenshotOverlayController.shared.lastSelectionRect {
                    Button("Repeat Last Region") { selectionRect = last }
                }
                Divider()
                Button("Capture Delay 3s") { onRecaptureWithDelay(3) }
                Button("Capture Delay 5s") { onRecaptureWithDelay(5) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .menuStyle(.borderlessButton)
            .frame(width: 36, height: 36)
            .help("More Actions")
        }
        .padding(6)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color.black.opacity(0.32)))
        )
        .shadow(color: .black.opacity(0.30), radius: 14, y: 4)
        .position(x: railX, y: railY)
    }

    private func dockToolButton(_ tool: AnnotationTool) -> some View {
        let isSelected = store.activeTool == tool
        let isHovered = hoveredTool == tool
        return Button {
            store.activeTool = tool
        } label: {
            Image(systemName: tool.systemImage)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(
                        isSelected ? Color.accentColor : (isHovered ? Color.white.opacity(0.12) : Color.clear)
                    )
                )
                .foregroundStyle(isSelected ? .white : Color.white.opacity(0.85))
        }
        .buttonStyle(.plain)
        .onHover { over in hoveredTool = over ? tool : (hoveredTool == tool ? nil : hoveredTool) }
        .help("\(tool.label) (\(tool.shortcutKey))")
        .accessibilityLabel("\(tool.label), shortcut \(tool.shortcutKey)")
    }

    private func railButton(icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.85))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private var styleCapsule: some View {
        HStack(spacing: 10) {
            // Color swatches (no outlines except selected ring)
            HStack(spacing: 5) {
                ForEach(Array(AnnotationColor.presets.enumerated()), id: \.offset) { _, swatch in
                    let sel = store.strokeColor.matchesRGB(swatch)
                    Button { store.setStrokeColor(swatch) } label: {
                        Circle()
                            .fill(swatch.swiftUIColor)
                            .frame(width: 15, height: 15)
                            .overlay(
                                Circle()
                                    .stroke(sel ? Color.accentColor : Color.clear, lineWidth: 2)
                                    .padding(-2.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    NSColorSampler().show { picked in
                        if let c = picked {
                            Task { @MainActor in
                                store.setStrokeColor(AnnotationColor(nsColor: c))
                            }
                        }
                    }
                } label: {
                    Image(systemName: "eyedropper")
                        .font(.system(size: 11.5))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Eyedropper")
            }

            // Width slider 1-24 + inline "N px" field
            HStack(spacing: 6) {
                Slider(
                    value: Binding(
                        get: { store.strokeWidth },
                        set: { store.setStrokeWidth($0, recordUndo: false) }
                    ),
                    in: 1...24,
                    onEditingChanged: { editing in
                        if editing { store.beginInteractiveEdit() } else { store.commitInteractiveEdit() }
                    }
                )
                .tint(.accentColor)
                .frame(width: 100)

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
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
            }

            // Line style previews
            HStack(spacing: 2) {
                ForEach(StrokeStyleKind.allCases) { st in
                    let isSel = store.strokeStyle == st
                    Button { store.setStrokeStyle(st) } label: {
                        Canvas { ctx, size in
                            var p = Path()
                            p.move(to: CGPoint(x: 4, y: size.height / 2))
                            p.addLine(to: CGPoint(x: size.width - 4, y: size.height / 2))
                            let dash: [CGFloat] = st == .solid ? [] : (st == .dashed ? [5, 3] : [1.5, 3])
                            ctx.stroke(p, with: .color(isSel ? .white : .primary),
                                       style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: dash))
                        }
                        .frame(width: 28, height: 22)
                        .background(Capsule().fill(isSel ? Color.accentColor : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .help(st.label)
                }
            }
            .padding(2)
            .background(Capsule().fill(Color.primary.opacity(0.07)))

            // Arrow head style (Filled / Open / Both)
            if store.activeTool == .arrow || store.selectedAnnotation?.kind == .arrow {
                HStack(spacing: 2) {
                    ForEach(ArrowHeadStyle.allCases) { h in
                        let isSel = store.arrowHeadStyle == h
                        Button { store.setArrowHeadStyle(h) } label: {
                            Text(h.label)
                                .font(.system(size: 10.5, weight: .medium))
                                .padding(.horizontal, 7)
                                .frame(height: 22)
                                .background(Capsule().fill(isSel ? Color.accentColor : Color.clear))
                                .foregroundStyle(isSel ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Capsule().fill(.ultraThinMaterial))
        .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
    }

    // MARK: - Pixel Loupe

    private func pixelLoupe(at pt: CGPoint) -> some View {
        let scaleX = CGFloat(frozenCG.width) / max(screenSize.width, 1)
        let scaleY = CGFloat(frozenCG.height) / max(screenSize.height, 1)
        let px = Int((pt.x * scaleX).rounded())
        let py = Int((pt.y * scaleY).rounded())
        let gridN = 9
        let cropRect = CGRect(x: max(0, px - gridN / 2), y: max(0, py - gridN / 2), width: gridN, height: gridN)
            .intersection(CGRect(x: 0, y: 0, width: frozenCG.width, height: frozenCG.height))
        let patch = frozenCG.cropping(to: cropRect)
        let hex = sampleHex(at: CGPoint(x: px, y: py))

        return VStack(spacing: 4) {
            ZStack {
                if let p = patch {
                    Image(decorative: p, scale: 1.0)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 90, height: 90)
                }
                Rectangle()
                    .stroke(Color.accentColor, lineWidth: 1.5)
                    .frame(width: 10, height: 10)
            }
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 2))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)

            Text(hex)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(.ultraThinMaterial))
        }
    }

    private func sampleHex(at pxPoint: CGPoint) -> String {
        let x = max(0, min(frozenCG.width - 1, Int(pxPoint.x)))
        let y = max(0, min(frozenCG.height - 1, Int(pxPoint.y)))
        guard let crop = frozenCG.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return "#000000" }
        var pixel: [UInt8] = [0, 0, 0, 0]
        let cs = CGColorSpaceCreateDeviceRGB()
        if let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                               space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return String(format: "#%02X%02X%02X", pixel[0], pixel[1], pixel[2])
    }

    // MARK: - Tool Settings Side Sheet

    private var toolSettingsSideSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Tool Settings").font(.headline)
                Spacer()
                Button { showToolSettingsSheet = false } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Save Folder").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(saveFolderURL.lastPathComponent)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Button("Choose…") {
                        let p = NSOpenPanel()
                        p.canChooseDirectories = true
                        p.canChooseFiles = false
                        if p.runModal() == .OK, let u = p.url { saveFolderURL = u }
                    }.controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Export Format").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $store.exportConfig.format) {
                    ForEach(ExportFormat.allCases) { f in Text(f.label).tag(f) }
                }.pickerStyle(.segmented).labelsHidden()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Beautify Export").font(.caption).foregroundStyle(.secondary)
                Picker("Background", selection: $store.beautify.background) {
                    ForEach(BeautifyBackground.allCases) { b in Text(b.label).tag(b) }
                }.pickerStyle(.menu)
                if store.beautify.isEnabled {
                    HStack {
                        Text("Padding").font(.caption)
                        Slider(value: $store.beautify.padding, in: 12...72).tint(.accentColor)
                    }
                    HStack {
                        Text("Radius").font(.caption)
                        Slider(value: $store.beautify.cornerRadius, in: 0...28).tint(.accentColor)
                    }
                    HStack {
                        Text("Shadow").font(.caption)
                        Slider(value: $store.beautify.shadowRadius, in: 0...48).tint(.accentColor)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Delayed Capture").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button("3s") { onRecaptureWithDelay(3) }.controlSize(.small)
                    Button("5s") { onRecaptureWithDelay(5) }.controlSize(.small)
                }
            }

            Spacer()
        }
        .padding(16)
        .frame(width: 240)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 18, x: -4)
        .padding(16)
    }

    // MARK: - Selection & Annotation Drag Logic

    private var selectionHandles: [ResizeHandle] {
        [.topLeft, .top, .topRight, .left, .right, .bottomLeft, .bottom, .bottomRight]
    }

    private func selectionHandlePoint(_ h: ResizeHandle, in r: CGRect) -> CGPoint {
        switch h {
        case .topLeft: return CGPoint(x: r.minX, y: r.minY)
        case .top: return CGPoint(x: r.midX, y: r.minY)
        case .topRight: return CGPoint(x: r.maxX, y: r.minY)
        case .left: return CGPoint(x: r.minX, y: r.midY)
        case .right: return CGPoint(x: r.maxX, y: r.midY)
        case .bottomLeft: return CGPoint(x: r.minX, y: r.maxY)
        case .bottom: return CGPoint(x: r.midX, y: r.maxY)
        case .bottomRight: return CGPoint(x: r.maxX, y: r.maxY)
        case .rotate: return CGPoint(x: r.midX, y: r.minY - 24)
        }
    }

    private func drawAnnotationSelection(_ ann: Annotation, showHandles: Bool, in ctx: inout GraphicsContext) {
        let corners = [
            ann.toWorld(CGPoint(x: ann.rect.minX, y: ann.rect.minY)),
            ann.toWorld(CGPoint(x: ann.rect.maxX, y: ann.rect.minY)),
            ann.toWorld(CGPoint(x: ann.rect.maxX, y: ann.rect.maxY)),
            ann.toWorld(CGPoint(x: ann.rect.minX, y: ann.rect.maxY))
        ]
        var box = Path()
        box.move(to: corners[0]); box.addLine(to: corners[1]); box.addLine(to: corners[2]); box.addLine(to: corners[3]); box.closeSubpath()
        ctx.stroke(box, with: .color(Color.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        guard showHandles else { return }
        for h in ResizeHandle.allCases {
            let p = ann.handlePosition(h, rotateOffset: 24)
            let r: CGFloat = h == .rotate ? 5 : 4
            let c = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            ctx.fill(c, with: .color(.white))
            ctx.stroke(c, with: .color(Color.accentColor), lineWidth: 1.5)
        }
    }

    private func beginDrag(at pt: CGPoint) {
        // 1. No selection yet: Shift-click selects whole display; click selects hovered window; drag creates region
        if selectionRect == nil {
            if NSEvent.modifierFlags.contains(.shift) {
                selectionRect = CGRect(origin: .zero, size: screenSize)
                ScreenshotOverlayController.shared.lastSelectionRect = selectionRect
                return
            }
            isCreatingSelection = true
            dragMode = .creatingSelection(start: pt)
            return
        }

        guard let sel = selectionRect else { return }

        // 2. Selection resize handles (24pt hit area = 12pt radius)
        for h in selectionHandles {
            let hp = selectionHandlePoint(h, in: sel)
            if hypot(pt.x - hp.x, pt.y - hp.y) <= 12 {
                dragMode = .resizingSelection(handle: h, orig: sel)
                return
            }
        }

        // 3. Selected annotation handles
        if store.selectedIDs.count == 1, let ann = store.selectedAnnotation,
           let h = ann.hitTestHandle(pt, handleRadius: 10, rotateOffset: 24) {
            store.beginInteractiveEdit()
            if h == .rotate {
                let a = atan2(pt.y - ann.center.y, pt.x - ann.center.x)
                dragMode = .rotatingAnnotation(id: ann.id, center: ann.center, startAngle: a, origRot: ann.rotation)
            } else {
                dragMode = .resizingAnnotation(id: ann.id, handle: h, origRect: ann.rect, origRot: ann.rotation)
            }
            return
        }

        // 4. Hit existing annotation (Shift multi-select, Option duplicate)
        if let hitID = store.hitTestAnnotation(at: pt, tolerance: 8) {
            if NSEvent.modifierFlags.contains(.shift) {
                store.select(hitID, additive: true)
            } else if !store.selectedIDs.contains(hitID) {
                store.select(hitID)
            }
            if NSEvent.modifierFlags.contains(.option) {
                _ = store.duplicateSelected(offset: 0)
            }
            store.beginInteractiveEdit()
            var origs: [UUID: CGRect] = [:]
            for a in store.annotations where store.selectedIDs.contains(a.id) { origs[a.id] = a.rect }
            dragMode = .movingAnnotation(origRects: origs, start: pt)
            return
        }

        store.select(nil)

        // 5. Inside selection with .select -> move selection; with drawing tool -> create annotation
        if sel.contains(pt) {
            if store.activeTool == .select {
                dragMode = .movingSelection(orig: sel, start: pt)
                return
            }
            beginCreateAnnotation(at: pt)
        }
    }

    private func beginCreateAnnotation(at pt: CGPoint) {
        let kind: AnnotationKind
        switch store.activeTool {
        case .arrow: kind = .arrow
        case .line: kind = .line
        case .rectangle: kind = .rectangle
        case .ellipse: kind = .ellipse
        case .freehand: kind = .freehand
        case .highlighter: kind = .highlighter
        case .text: kind = .text
        case .step: kind = .step
        case .blur: kind = .blur
        case .spotlight: kind = .spotlight
        default: return
        }

        store.beginInteractiveEdit()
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
            ann.rect = CGRect(x: pt.x, y: pt.y, width: 180, height: 40)
            store.annotations.append(ann)
            store.select(ann.id)
            store.commitInteractiveEdit()
            editingTextID = ann.id
            editingTextDraft = ann.text
            return
        }
        if kind == .step {
            let s = store.stepSize
            ann.rect = CGRect(x: pt.x - s / 2, y: pt.y - s / 2, width: s, height: s)
            store.nextStepCounter += 1
            store.annotations.append(ann)
            store.select(ann.id)
            store.commitInteractiveEdit()
            return
        }
        if kind == .freehand || kind == .highlighter {
            ann.normPoints = [CGPoint(x: 0.5, y: 0.5)]
        }
        store.annotations.append(ann)
        store.select(ann.id)
        dragMode = .creatingAnnotation(id: ann.id, start: pt, rawPoints: [pt])
    }

    private func updateDrag(to pt: CGPoint) {
        switch dragMode {
        case .none: break
        case .creatingSelection(let start):
            let r = CGRect(x: min(start.x, pt.x), y: min(start.y, pt.y),
                           width: abs(pt.x - start.x), height: abs(pt.y - start.y))
            selectionRect = r

        case .movingSelection(let orig, let start):
            var next = orig.offsetBy(dx: pt.x - start.x, dy: pt.y - start.y)
            snapGuideX = nil; snapGuideY = nil
            let tol: CGFloat = 6
            if abs(next.midX - screenSize.width / 2) < tol {
                if snapGuideX == nil && prefs.hapticSnap {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
                next.origin.x = screenSize.width / 2 - next.width / 2; snapGuideX = screenSize.width / 2
            } else if abs(next.minX) < tol {
                if snapGuideX == nil && prefs.hapticSnap {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
                next.origin.x = 0; snapGuideX = 0
            } else if abs(next.maxX - screenSize.width) < tol {
                if snapGuideX == nil && prefs.hapticSnap {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
                next.origin.x = screenSize.width - next.width; snapGuideX = screenSize.width
            }
            if abs(next.midY - screenSize.height / 2) < tol {
                next.origin.y = screenSize.height / 2 - next.height / 2; snapGuideY = screenSize.height / 2
            } else if abs(next.minY) < tol {
                next.origin.y = 0; snapGuideY = 0
            } else if abs(next.maxY - screenSize.height) < tol {
                next.origin.y = screenSize.height - next.height; snapGuideY = screenSize.height
            }
            selectionRect = next

        case .resizingSelection(let handle, let orig):
            var minX = orig.minX, maxX = orig.maxX, minY = orig.minY, maxY = orig.maxY
            let minD: CGFloat = 24
            switch handle {
            case .topLeft:     minX = min(pt.x, maxX - minD); minY = min(pt.y, maxY - minD)
            case .top:         minY = min(pt.y, maxY - minD)
            case .topRight:    maxX = max(pt.x, minX + minD); minY = min(pt.y, maxY - minD)
            case .left:        minX = min(pt.x, maxX - minD)
            case .right:       maxX = max(pt.x, minX + minD)
            case .bottomLeft:  minX = min(pt.x, maxX - minD); maxY = max(pt.y, minY + minD)
            case .bottom:      maxY = max(pt.y, minY + minD)
            case .bottomRight: maxX = max(pt.x, minX + minD); maxY = max(pt.y, minY + minD)
            case .rotate: break
            }
            selectionRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        case .movingAnnotation(let origRects, let start):
            let dx = pt.x - start.x, dy = pt.y - start.y
            for idx in store.annotations.indices {
                if let orig = origRects[store.annotations[idx].id] {
                    store.annotations[idx].rect = orig.offsetBy(dx: dx, dy: dy)
                }
            }

        case .rotatingAnnotation(let id, let center, let startAngle, let origRot):
            guard let idx = store.annotations.firstIndex(where: { $0.id == id }) else { return }
            var next = origRot + (atan2(pt.y - center.y, pt.x - center.x) - startAngle)
            if NSEvent.modifierFlags.contains(.shift) {
                let step = CGFloat.pi / 12
                next = (next / step).rounded() * step
            }
            store.annotations[idx].rotation = next

        case .resizingAnnotation(let id, let handle, let origRect, let origRot):
            guard let idx = store.annotations.firstIndex(where: { $0.id == id }) else { return }
            let c = CGPoint(x: origRect.midX, y: origRect.midY)
            let dx = pt.x - c.x, dy = pt.y - c.y
            let localPt = CGPoint(x: c.x + dx * cos(-origRot) - dy * sin(-origRot),
                                  y: c.y + dx * sin(-origRot) + dy * cos(-origRot))
            var minX = origRect.minX, maxX = origRect.maxX, minY = origRect.minY, maxY = origRect.maxY
            let minD: CGFloat = 12
            switch handle {
            case .topLeft:     minX = min(localPt.x, maxX - minD); minY = min(localPt.y, maxY - minD)
            case .top:         minY = min(localPt.y, maxY - minD)
            case .topRight:    maxX = max(localPt.x, minX + minD); minY = min(localPt.y, maxY - minD)
            case .left:        minX = min(localPt.x, maxX - minD)
            case .right:       maxX = max(localPt.x, minX + minD)
            case .bottomLeft:  minX = min(localPt.x, maxX - minD); maxY = max(localPt.y, minY + minD)
            case .bottom:      maxY = max(localPt.y, minY + minD)
            case .bottomRight: maxX = max(localPt.x, minX + minD); maxY = max(localPt.y, minY + minD)
            case .rotate: break
            }
            store.annotations[idx].rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        case .creatingAnnotation(let id, let start, var rawPoints):
            guard let idx = store.annotations.firstIndex(where: { $0.id == id }) else { return }
            let kind = store.annotations[idx].kind
            if kind == .freehand || kind == .highlighter {
                if let last = rawPoints.last, hypot(pt.x - last.x, pt.y - last.y) >= 2 {
                    rawPoints.append(pt)
                    dragMode = .creatingAnnotation(id: id, start: start, rawPoints: rawPoints)
                    let minX = rawPoints.map(\.x).min() ?? pt.x, maxX = rawPoints.map(\.x).max() ?? pt.x
                    let minY = rawPoints.map(\.y).min() ?? pt.y, maxY = rawPoints.map(\.y).max() ?? pt.y
                    let w = max(maxX - minX, 2), h = max(maxY - minY, 2)
                    store.annotations[idx].rect = CGRect(x: minX, y: minY, width: w, height: h)
                    store.annotations[idx].normPoints = rawPoints.map { CGPoint(x: ($0.x - minX) / w, y: ($0.y - minY) / h) }
                }
            } else {
                let minX = min(start.x, pt.x), minY = min(start.y, pt.y)
                let w = max(abs(pt.x - start.x), 2), h = max(abs(pt.y - start.y), 2)
                store.annotations[idx].rect = CGRect(x: minX, y: minY, width: w, height: h)
                if kind == .arrow || kind == .line {
                    store.annotations[idx].startNorm = CGPoint(x: (start.x - minX) / w, y: (start.y - minY) / h)
                    store.annotations[idx].endNorm = CGPoint(x: (pt.x - minX) / w, y: (pt.y - minY) / h)
                }
            }
        }
    }

    private func endDrag() {
        if case .creatingSelection = dragMode {
            isCreatingSelection = false
            if let r = selectionRect, r.width < 8 && r.height < 8 {
                if let hw = hoveredWindow {
                    selectionRect = hw.frame
                } else {
                    selectionRect = nil
                }
            }
            if let r = selectionRect {
                ScreenshotOverlayController.shared.lastSelectionRect = r
                if prefs.quickMode {
                    quickModeTimer?.cancel()
                    let work = DispatchWorkItem { copyAndClose(sel: r) }
                    quickModeTimer = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
                }
            }
        }
        snapGuideX = nil
        snapGuideY = nil
        dragMode = .none
        store.commitInteractiveEdit()
    }

    // MARK: - Actions (Copy, Save, Share, Smart Redact)

    private func renderCroppedComposite(for sel: CGRect) -> NSImage? {
        guard let croppedBase = AnnotationRenderer.cropImage(frozenImage, to: sel) else { return nil }
        let shifted = store.annotations.map { ann -> Annotation in
            var copy = ann
            copy.rect = copy.rect.offsetBy(dx: -sel.minX, dy: -sel.minY)
            return copy
        }
        return AnnotationRenderer.renderComposite(
            baseImage: croppedBase,
            annotations: shifted,
            beautify: store.beautify,
            exportScale: store.exportConfig.scale
        )
    }

    private func copyAndClose(sel: CGRect) {
        guard let img = renderCroppedComposite(for: sel),
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        pb.setData(tiff, forType: .tiff)
        showToast("Copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onDismiss() }
    }

    private func saveCropped(sel: CGRect, force: Bool = false) {
        if !force && prefs.warnOnSecrets && !detectedSensitiveRects.isEmpty {
            pendingSaveRect = sel
            showSecretWarning = true
            return
        }
        guard let croppedBase = AnnotationRenderer.cropImage(frozenImage, to: sel) else { return }
        let shifted = store.annotations.map { ann -> Annotation in
            var copy = ann
            copy.rect = copy.rect.offsetBy(dx: -sel.minX, dy: -sel.minY)
            return copy
        }
        let folder = prefs.saveFolderURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(prefs.resolveFilename())
        if AnnotationRenderer.saveImage(
            baseImage: croppedBase, annotations: shifted,
            beautify: store.beautify, format: prefs.format, scale: prefs.exportScale, to: url
        ) {
            history.record(url: url, appName: NSWorkspace.shared.frontmostApplication?.localizedName ?? "Screen", ocrText: "")
            showToast("Saved to \(folder.lastPathComponent)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { onDismiss() }
        } else {
            showToast("Save failed")
        }
    }

    private func blurDetectedSecrets() {
        guard !detectedSensitiveRects.isEmpty else { return }
        store.pushUndoSnapshot()
        for r in detectedSensitiveRects {
            store.annotations.append(Annotation(kind: .blur, rect: r, blurMode: store.blurMode, blurScale: store.blurScale))
        }
        let count = detectedSensitiveRects.count
        detectedSensitiveRects = []
        showToast("Blurred \(count) item\(count == 1 ? "" : "s")")
    }

    private func runScrollingCapture(sel: CGRect) {
        showToast("Scrolling capture…")
        ScrollingCaptureHelper.captureStitched(displayID: displayID, screenSize: screenSize, selection: sel) { img in
            if let img = img {
                onOpenInEditor(img)
            } else {
                showToast("Scroll capture failed")
            }
        }
    }

    private func runGIFCapture(sel: CGRect) {
        let url = prefs.saveFolderURL.appendingPathComponent("Capture-\(Int(Date().timeIntervalSince1970)).gif")
        showToast("Recording 3s GIF…")
        ShortGIFRecorder.recordGIF(displayID: displayID, screenSize: screenSize, selection: sel, to: url) { ok in
            showToast(ok ? "Saved GIF to \(prefs.saveFolderURL.lastPathComponent)" : "GIF failed")
            if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { onDismiss() } }
        }
    }

    private var historyDrawerView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("History").font(.headline)
                Spacer()
                Button { historyFavOnly.toggle() } label: {
                    Image(systemName: historyFavOnly ? "star.fill" : "star")
                        .foregroundStyle(historyFavOnly ? .yellow : .secondary)
                }.buttonStyle(.plain)
                Button { showHistoryDrawer = false } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            }
            TextField("Search OCR, app, tag…", text: $historyQuery)
                .textFieldStyle(.roundedBorder)
                .font(.caption)

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(history.filtered(query: historyQuery, favoritesOnly: historyFavOnly)) { item in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.fileURL.lastPathComponent).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                                Text(item.appName).font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { history.toggleFavorite(item.id) } label: {
                                Image(systemName: item.isFavorite ? "star.fill" : "star")
                                    .font(.system(size: 11))
                                    .foregroundStyle(item.isFavorite ? .yellow : .secondary)
                            }.buttonStyle(.plain)
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                        .onTapGesture {
                            if let img = NSImage(contentsOf: item.fileURL) { onOpenInEditor(img) }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 240)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 16, x: 4)
        .padding(16)
    }

    private func shareCropped(sel: CGRect) {
        guard let img = renderCroppedComposite(for: sel),
              let win = NSApp.keyWindow, let content = win.contentView else { return }
        let picker = NSSharingServicePicker(items: [img])
        picker.show(relativeTo: NSRect(x: sel.maxX, y: screenSize.height - sel.midY, width: 1, height: 1), of: content, preferredEdge: .maxX)
    }

    private func runSmartRedact(in sel: CGRect) {
        guard let croppedBase = AnnotationRenderer.cropImage(frozenImage, to: sel) else { return }
        let regions = AnnotationRenderer.detectSensitiveRegions(in: croppedBase)
        guard !regions.isEmpty else {
            showToast("No sensitive text detected")
            return
        }
        detectedSensitiveRects = regions.map { $0.offsetBy(dx: sel.minX, dy: sel.minY) }
    }

    private func commitWidthField() {
        if let v = Double(widthFieldText) { store.setStrokeWidth(CGFloat(v)) }
        widthFieldText = "\(Int(store.strokeWidth.rounded()))"
    }

    private func showToast(_ msg: String) {
        toastMessage = msg
    }

    private var textEditSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Text").font(.headline)
            TextEditor(text: $editingTextDraft)
                .font(.system(size: 14))
                .frame(width: 300, height: 80)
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

    private func commitTextEdit() {
        if let id = editingTextID, let idx = store.annotations.firstIndex(where: { $0.id == id }) {
            let t = editingTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            store.pushUndoSnapshot()
            store.annotations[idx].text = t.isEmpty ? "Text" : t
        }
        editingTextID = nil
    }

    // MARK: - Keyboard Shortcuts

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // On multi-display setups, only the key window's overlay handles keyboard shortcuts
            if let kw = NSApp.keyWindow, kw.frame.size != screenSize { return event }
            if editingTextID != nil || widthFieldFocused { return event }
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if event.keyCode == 53 { // Esc
                onDismiss()
                return nil
            }
            if event.keyCode == 36, mods.isEmpty, let sel = selectionRect { // Return = copy & close
                copyAndClose(sel: sel)
                return nil
            }
            if mods == [.command] {
                switch chars {
                case "z": store.undo(); return nil
                case "s": if let sel = selectionRect { saveCropped(sel: sel) }; return nil
                case "c": if let sel = selectionRect { copyAndClose(sel: sel) }; return nil
                default: break
                }
            } else if mods == [.command, .shift], chars == "z" {
                store.redo(); return nil
            } else if mods.isEmpty || mods == [.shift] {
                let shift = mods == [.shift]
                switch event.keyCode {
                case 51, 117:
                    if !store.selectedIDs.isEmpty { store.deleteSelected(); return nil }
                case 123: // Left
                    if !store.selectedIDs.isEmpty { store.nudgeSelected(dx: shift ? -10 : -1, dy: 0); return nil }
                    if var r = selectionRect {
                        if shift { r.size.width = max(24, r.size.width - 4) } else { r.origin.x -= 1 }
                        selectionRect = r; return nil
                    }
                case 124: // Right
                    if !store.selectedIDs.isEmpty { store.nudgeSelected(dx: shift ? 10 : 1, dy: 0); return nil }
                    if var r = selectionRect {
                        if shift { r.size.width += 4 } else { r.origin.x += 1 }
                        selectionRect = r; return nil
                    }
                case 125: // Down
                    if !store.selectedIDs.isEmpty { store.nudgeSelected(dx: 0, dy: shift ? 10 : 1); return nil }
                    if var r = selectionRect {
                        if shift { r.size.height += 4 } else { r.origin.y += 1 }
                        selectionRect = r; return nil
                    }
                case 126: // Up
                    if !store.selectedIDs.isEmpty { store.nudgeSelected(dx: 0, dy: shift ? -10 : -1); return nil }
                    if var r = selectionRect {
                        if shift { r.size.height = max(24, r.size.height - 4) } else { r.origin.y -= 1 }
                        selectionRect = r; return nil
                    }
                default:
                    if mods.isEmpty {
                        quickModeTimer?.cancel()
                        switch chars {
                        case "w":
                            if let hw = hoveredWindow { selectionRect = hw.frame; return nil }
                        case "f":
                            selectionRect = CGRect(origin: .zero, size: screenSize); return nil
                        case "v": store.activeTool = .select; return nil
                        case "a": store.activeTool = .arrow; return nil
                        case "l": store.activeTool = .line; return nil
                        case "r":
                            if selectionRect == nil { isCreatingSelection = false; return nil }
                            store.activeTool = .rectangle; return nil
                        case "o": store.activeTool = .ellipse; return nil
                        case "p": store.activeTool = .freehand; return nil
                        case "h": store.activeTool = .highlighter; return nil
                        case "t": store.activeTool = .text; return nil
                        case "n": store.activeTool = .step; return nil
                        case "b": store.activeTool = .blur; return nil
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
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
    }
}
