import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BoardEditorView: View {
    @ObservedObject var board: BoardStore
    let onExitBoard: () -> Void

    @ObservedObject private var recents = RecentCapturesStore.shared
    @Environment(\.colorScheme) private var scheme

    @State private var zoom: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var panStart: CGSize? = nil
    @State private var toast: String? = nil

    // Drag states
    @State private var draggingCardID: UUID? = nil
    @State private var dragCardOrigFrames: [UUID: CGRect] = [:]
    @State private var snapGuideX: CGFloat? = nil
    @State private var snapGuideY: CGFloat? = nil

    @State private var resizingCardID: UUID? = nil
    @State private var resizeOrigFrame: CGRect = .zero

    @State private var connectingFrom: (cardID: UUID, edge: CardEdge, startPt: CGPoint)? = nil
    @State private var connectingCurrentPt: CGPoint = .zero

    @State private var draggingItemID: UUID? = nil
    @State private var dragItemOrigRect: CGRect = .zero

    // Popovers
    @State private var showCanvasPopover: Bool = false
    @State private var showExportPopover: Bool = false
    @State private var exportFormat: BoardExportFormat = .png
    @State private var exportScale: Int = 2
    @State private var exportPadding: CGFloat = 48

    @State private var keyMonitor: Any? = nil

    var body: some View {
        VStack(spacing: 0) {
            boardToolbar
            Divider()
            HStack(spacing: 0) {
                boardCanvas
                if board.selectedCard != nil || board.selectedConnector != nil || board.selectedItem != nil {
                    Divider()
                    boardInspector
                        .frame(width: 240)
                        .background(.ultraThinMaterial)
                }
            }
        }
        .frame(minWidth: 960, minHeight: 620)
        .overlay(alignment: .bottom) {
            if let msg = toast {
                Text(msg)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.black.opacity(0.78)))
                    .padding(.bottom, 18)
            }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: nil) { providers in
            handleDrop(providers)
        }
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
    }

    // MARK: - Toolbar

    private var boardToolbar: some View {
        HStack(spacing: 8) {
            Button { onExitBoard() } label: {
                Label("Single", systemImage: "chevron.left")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Return to Single Screenshot Editor")

            Menu {
                Button("Capture Region") { captureAndAddCard() }
                Button("Paste Image (⌘V)") { pasteCardFromClipboard() }
                Button("Open Image File…") { openImageFile() }
                if !recents.urls.isEmpty {
                    Divider()
                    Menu("From History") {
                        ForEach(recents.urls, id: \.self) { url in
                            Button(url.lastPathComponent) {
                                if let img = NSImage(contentsOf: url) {
                                    board.addCard(image: img)
                                    showToast("Added from History")
                                }
                            }
                        }
                    }
                }
                Divider()
                Toggle("Capture Sequence (auto-connect & number)", isOn: $board.captureSequenceActive)
            } label: {
                Label("Add Screenshot", systemImage: "plus.rectangle.on.rectangle")
                    .font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                ForEach(BoardItemKind.allCases) { kind in
                    Button(kind.label) {
                        board.addItem(kind, at: CGPoint(x: 120 - panOffset.width / zoom, y: 120 - panOffset.height / zoom))
                    }
                }
            } label: {
                Label("Add", systemImage: "square.on.circle")
                    .font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                ForEach(BoardTemplate.allCases) { t in
                    Button(t.label) {
                        board.applyTemplate(t)
                        showToast("Applied \(t.label)")
                    }
                }
            } label: {
                Label("Templates", systemImage: "rectangle.3.group")
                    .font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                Section("Auto-Layout") {
                    ForEach(BoardAutoLayoutKind.allCases) { l in
                        Button(l.label) { board.autoLayout(l) }
                    }
                }
                Divider()
                Section("Align Selected") {
                    Button("Align Left") { board.alignSelected(.left) }
                    Button("Align Center X") { board.alignSelected(.centerX) }
                    Button("Align Right") { board.alignSelected(.right) }
                    Button("Align Top") { board.alignSelected(.top) }
                    Button("Align Center Y") { board.alignSelected(.centerY) }
                    Button("Align Bottom") { board.alignSelected(.bottom) }
                }
                Divider()
                Button("Distribute Horizontally") { board.distributeSelected(horizontal: true) }
                Button("Distribute Vertically") { board.distributeSelected(horizontal: false) }
                Button("Match Same Width") { board.matchWidthSelected() }
            } label: {
                Label("Arrange", systemImage: "align.horizontal.left")
                    .font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Divider().frame(height: 18)

            Button { board.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(.borderless).disabled(!board.canUndo).help("Undo (⌘Z)")
            Button { board.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .buttonStyle(.borderless).disabled(!board.canRedo).help("Redo (⇧⌘Z)")

            if board.captureSequenceActive {
                Label("Sequence ON", systemImage: "link.badge.plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor))
            }

            Spacer()

            Button { showCanvasPopover.toggle() } label: {
                Image(systemName: "checkerboard.rectangle")
            }
            .buttonStyle(.borderless)
            .help("Canvas Background & Size")
            .popover(isPresented: $showCanvasPopover, arrowEdge: .bottom) {
                canvasSettingsPopover
            }

            Button { fitAll() } label: {
                Text("\(Int((zoom * 100).rounded()))%")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Fit All")

            Button { pinBoard() } label: {
                Image(systemName: "pin")
            }
            .buttonStyle(.borderless)
            .help("Pin Board")

            Button { copyBoard() } label: {
                Text("Copy").font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button { showExportPopover.toggle() } label: {
                Text("Export ▾").font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .popover(isPresented: $showExportPopover, arrowEdge: .bottom) {
                exportPopover
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(.ultraThinMaterial)
    }

    // MARK: - Canvas

    private var boardCanvas: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // Background layer
                boardBackgroundView
                    .contentShape(Rectangle())
                    .onTapGesture { board.clearSelection() }
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { v in
                                if panStart == nil { panStart = panOffset }
                                panOffset = CGSize(
                                    width: (panStart?.width ?? 0) + v.translation.width,
                                    height: (panStart?.height ?? 0) + v.translation.height
                                )
                            }
                            .onEnded { _ in panStart = nil }
                    )

                // World-space content
                ZStack(alignment: .topLeading) {
                    if case .fixed(let w, let h) = board.canvasMode {
                        Rectangle()
                            .stroke(Color.accentColor.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                            .frame(width: w, height: h)
                            .allowsHitTesting(false)
                    }

                    // Section frames behind cards
                    ForEach(board.items.filter { $0.kind == .sectionFrame }) { item in
                        boardItemView(item)
                    }

                    // Connectors
                    Canvas { ctx, _ in
                        for conn in board.connectors {
                            drawConnectorPreview(conn, in: &ctx)
                        }
                        if let active = connectingFrom {
                            var p = Path()
                            p.move(to: active.startPt)
                            p.addLine(to: connectingCurrentPt)
                            ctx.stroke(p, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                        }
                        if let gx = snapGuideX {
                            var p = Path()
                            p.move(to: CGPoint(x: gx, y: -2000))
                            p.addLine(to: CGPoint(x: gx, y: 4000))
                            ctx.stroke(p, with: .color(.accentColor.opacity(0.75)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        }
                        if let gy = snapGuideY {
                            var p = Path()
                            p.move(to: CGPoint(x: -2000, y: gy))
                            p.addLine(to: CGPoint(x: 4000, y: gy))
                            ctx.stroke(p, with: .color(.accentColor.opacity(0.75)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        }
                    }
                    .allowsHitTesting(false)

                    // Cards
                    ForEach(board.cards) { card in
                        boardCardView(card)
                    }

                    // Foreground items
                    ForEach(board.items.filter { $0.kind != .sectionFrame }) { item in
                        boardItemView(item)
                    }
                }
                .scaleEffect(zoom, anchor: .topLeading)
                .offset(panOffset)
            }
            .clipped()
            .gesture(
                MagnificationGesture().onChanged { val in
                    zoom = max(0.2, min(3.0, val))
                }
            )
            .onAppear {
                if board.cards.count > 0 {
                    fitAll(in: geo.size)
                }
            }
        }
    }

    @ViewBuilder
    private var boardBackgroundView: some View {
        switch board.background {
        case .transparent:
            Color(white: scheme == .dark ? 0.14 : 0.88)
        case .solid:
            board.backgroundColor.swiftUIColor
        case .grid:
            ZStack {
                board.backgroundColor.swiftUIColor
                Canvas { ctx, size in
                    let step: CGFloat = 24 * zoom
                    guard step >= 6 else { return }
                    var p = Path()
                    for x in stride(from: panOffset.width.truncatingRemainder(dividingBy: step), through: size.width, by: step) {
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for y in stride(from: panOffset.height.truncatingRemainder(dividingBy: step), through: size.height, by: step) {
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    ctx.stroke(p, with: .color(Color.primary.opacity(0.08)), lineWidth: 1)
                }
            }
        case .dots:
            ZStack {
                board.backgroundColor.swiftUIColor
                Canvas { ctx, size in
                    let step: CGFloat = 24 * zoom
                    guard step >= 8 else { return }
                    let ox = panOffset.width.truncatingRemainder(dividingBy: step)
                    let oy = panOffset.height.truncatingRemainder(dividingBy: step)
                    for x in stride(from: ox, through: size.width, by: step) {
                        for y in stride(from: oy, through: size.height, by: step) {
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(Color.primary.opacity(0.16)))
                        }
                    }
                }
            }
        }
    }

    private func boardCardView(_ card: BoardCard) -> some View {
        let isSelected = board.selectedCardIDs.contains(card.id)
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                if card.windowFrame == .macOSWindow {
                    HStack(spacing: 6) {
                        Circle().fill(Color.red.opacity(0.9)).frame(width: 9, height: 9)
                        Circle().fill(Color.yellow.opacity(0.9)).frame(width: 9, height: 9)
                        Circle().fill(Color.green.opacity(0.9)).frame(width: 9, height: 9)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(Color(white: 0.2))
                }
                ZStack {
                    Image(nsImage: card.image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: card.frame.width, height: card.frame.height)
                    if !card.annotations.isEmpty {
                        Canvas { ctx, sz in
                            ctx.withCGContext { cg in
                                cg.saveGState()
                                cg.scaleBy(x: sz.width / max(card.image.size.width, 1), y: sz.height / max(card.image.size.height, 1))
                                for ann in card.annotations where !ann.isHidden {
                                    AnnotationRenderer.draw(ann, in: cg, baseImage: card.image)
                                }
                                cg.restoreGState()
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: card.windowFrame == .deviceFrame ? 16 : 8))
            .overlay(
                RoundedRectangle(cornerRadius: card.windowFrame == .deviceFrame ? 16 : 8)
                    .stroke(isSelected ? Color.accentColor : card.borderColor.swiftUIColor, lineWidth: isSelected ? 2 : card.borderWidth)
            )
            .shadow(color: Color.black.opacity(0.35), radius: card.shadowRadius, y: 6)

            if let badge = card.stepBadge {
                Text("\(badge)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.accentColor))
                    .offset(x: -10, y: -10)
            }

            if !card.caption.isEmpty {
                Text(card.caption)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: card.frame.width)
                    .offset(y: card.frame.height + (card.windowFrame == .macOSWindow ? 28 : 6))
            }

            // Edge connector ports + bottom-right aspect-locked resize handle when selected
            if isSelected {
                connectorPort(card: card, edge: .right, offset: CGPoint(x: card.frame.width, y: card.frame.height / 2))
                connectorPort(card: card, edge: .left, offset: CGPoint(x: 0, y: card.frame.height / 2))
                connectorPort(card: card, edge: .bottom, offset: CGPoint(x: card.frame.width / 2, y: card.frame.height))
                connectorPort(card: card, edge: .top, offset: CGPoint(x: card.frame.width / 2, y: 0))

                // Corner resize handle (aspect locked)
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .position(x: card.frame.width, y: card.frame.height)
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { v in
                                if resizingCardID == nil {
                                    board.beginInteractiveEdit()
                                    resizingCardID = card.id
                                    resizeOrigFrame = card.frame
                                }
                                if let idx = board.cards.firstIndex(where: { $0.id == card.id }) {
                                    let newW = max(100, resizeOrigFrame.width + v.translation.width)
                                    let newH = max(60, newW / max(board.cards[idx].aspectRatio, 0.1))
                                    board.cards[idx].frame.size = CGSize(width: newW, height: newH)
                                }
                            }
                            .onEnded { _ in
                                resizingCardID = nil
                                board.commitInteractiveEdit()
                            }
                    )
            }
        }
        .rotationEffect(.radians(card.rotation))
        .position(x: card.frame.midX, y: card.frame.midY)
        .onTapGesture {
            board.selectCard(card.id, additive: NSEvent.modifierFlags.contains(.shift))
        }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if draggingCardID == nil {
                        if !board.selectedCardIDs.contains(card.id) {
                            board.selectCard(card.id)
                        }
                        board.beginInteractiveEdit()
                        draggingCardID = card.id
                        dragCardOrigFrames = Dictionary(uniqueKeysWithValues: board.cards.filter { board.selectedCardIDs.contains($0.id) }.map { ($0.id, $0.frame) })
                    }
                    var dx = v.translation.width
                    var dy = v.translation.height
                    snapGuideX = nil
                    snapGuideY = nil
                    if let orig = dragCardOrigFrames[card.id] {
                        let candX = orig.minX + dx
                        let candY = orig.minY + dy
                        for other in board.cards where !board.selectedCardIDs.contains(other.id) {
                            if abs(candX - other.frame.minX) < 8 { dx = other.frame.minX - orig.minX; snapGuideX = other.frame.minX }
                            if abs(candY - other.frame.minY) < 8 { dy = other.frame.minY - orig.minY; snapGuideY = other.frame.minY }
                        }
                    }
                    for idx in board.cards.indices {
                        if let orig = dragCardOrigFrames[board.cards[idx].id] {
                            board.cards[idx].frame.origin = CGPoint(x: orig.minX + dx, y: orig.minY + dy)
                        }
                    }
                }
                .onEnded { _ in
                    draggingCardID = nil
                    snapGuideX = nil
                    snapGuideY = nil
                    board.commitInteractiveEdit()
                }
        )
    }

    private func connectorPort(card: BoardCard, edge: CardEdge, offset: CGPoint) -> some View {
        let worldPt = CGPoint(x: card.frame.minX + offset.x, y: card.frame.minY + offset.y)
        return Circle()
            .fill(Color.accentColor)
            .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            .frame(width: 11, height: 11)
            .position(x: offset.x, y: offset.y)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { v in
                        if connectingFrom == nil {
                            connectingFrom = (card.id, edge, worldPt)
                        }
                        connectingCurrentPt = CGPoint(
                            x: worldPt.x + v.translation.width / zoom,
                            y: worldPt.y + v.translation.height / zoom
                        )
                    }
                    .onEnded { _ in
                        if let from = connectingFrom {
                            if let target = board.cards.first(where: { $0.id != from.cardID && $0.frame.insetBy(dx: -16, dy: -16).contains(connectingCurrentPt) }) {
                                board.addConnector(from: from.cardID, fromEdge: from.edge, to: target.id, toEdge: .auto)
                            }
                        }
                        connectingFrom = nil
                    }
            )
    }

    private func drawConnectorPreview(_ conn: BoardConnector, in ctx: inout GraphicsContext) {
        guard let f = board.cards.first(where: { $0.id == conn.fromCardID }),
              let t = board.cards.first(where: { $0.id == conn.toCardID }) else { return }
        let a = f.edgePoint(conn.fromEdge, toward: CGPoint(x: t.frame.midX, y: t.frame.midY))
        let b = t.edgePoint(conn.toEdge, toward: CGPoint(x: f.frame.midX, y: f.frame.midY))
        var p = Path()
        p.move(to: a)
        var endAngle = atan2(b.y - a.y, b.x - a.x)
        switch conn.routing {
        case .straight:
            p.addLine(to: b)
        case .elbow:
            let mx = (a.x + b.x) / 2
            p.addLine(to: CGPoint(x: mx, y: a.y))
            p.addLine(to: CGPoint(x: mx, y: b.y))
            p.addLine(to: b)
            endAngle = atan2(0, b.x - mx)
        case .curved:
            let ctrl = CGPoint(x: (a.x + b.x) / 2, y: min(a.y, b.y) - 36)
            p.addQuadCurve(to: b, control: ctrl)
            endAngle = atan2(b.y - ctrl.y, b.x - ctrl.x)
        }
        let col = conn.color.swiftUIColor
        ctx.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: conn.lineWidth, lineCap: .round, dash: conn.dashed ? [8, 6] : []))
        if conn.showArrowHead {
            let len: CGFloat = 12, ang: CGFloat = .pi / 6
            var head = Path()
            head.move(to: b)
            head.addLine(to: CGPoint(x: b.x - len * cos(endAngle - ang), y: b.y - len * sin(endAngle - ang)))
            head.addLine(to: CGPoint(x: b.x - len * cos(endAngle + ang), y: b.y - len * sin(endAngle + ang)))
            head.closeSubpath()
            ctx.fill(head, with: .color(col))
        }
    }

    private func boardItemView(_ item: BoardItem) -> some View {
        let isSel = board.selectedItemID == item.id
        return Group {
            switch item.kind {
            case .sectionFrame:
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(item.color.swiftUIColor)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSel ? Color.accentColor : item.color.withAlpha(0.55).swiftUIColor, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                    Text(item.text)
                        .font(.system(size: item.fontSize, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(10)
                }
            case .stickyNote:
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(item.color.swiftUIColor)
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                    Text(item.text)
                        .font(.system(size: item.fontSize, weight: .medium))
                        .foregroundStyle(.black.opacity(0.85))
                        .padding(10)
                }
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSel ? Color.accentColor : Color.clear, lineWidth: 2))
            case .text:
                Text(item.text)
                    .font(.system(size: item.fontSize, weight: .bold))
                    .foregroundStyle(item.color.swiftUIColor)
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(isSel ? Color.accentColor : Color.clear, lineWidth: 1.5))
            case .rectangle:
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSel ? Color.accentColor : item.color.swiftUIColor, lineWidth: 2.5)
            case .ellipse:
                Ellipse()
                    .stroke(isSel ? Color.accentColor : item.color.swiftUIColor, lineWidth: 2.5)
            }
        }
        .frame(width: item.rect.width, height: item.rect.height)
        .position(x: item.rect.midX, y: item.rect.midY)
        .onTapGesture {
            board.clearSelection()
            board.selectedItemID = item.id
        }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if draggingItemID == nil {
                        board.beginInteractiveEdit()
                        draggingItemID = item.id
                        dragItemOrigRect = item.rect
                    }
                    if let idx = board.items.firstIndex(where: { $0.id == item.id }) {
                        board.items[idx].rect.origin = CGPoint(x: dragItemOrigRect.minX + v.translation.width, y: dragItemOrigRect.minY + v.translation.height)
                    }
                }
                .onEnded { _ in
                    draggingItemID = nil
                    board.commitInteractiveEdit()
                }
        )
    }

    // MARK: - Inspector

    private var boardInspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let card = board.selectedCard, let idx = board.cards.firstIndex(where: { $0.id == card.id }) {
                    Text("Card Properties").font(.headline)
                    TextField("Caption", text: $board.cards[idx].caption)
                        .textFieldStyle(.roundedBorder)
                    Picker("Frame", selection: $board.cards[idx].windowFrame) {
                        ForEach(BoardCardFrame.allCases) { f in Text(f.label).tag(f) }
                    }
                    HStack {
                        Text("Border").font(.caption)
                        Slider(value: $board.cards[idx].borderWidth, in: 0...8).tint(.accentColor)
                    }
                    HStack {
                        Text("Shadow").font(.caption)
                        Slider(value: $board.cards[idx].shadowRadius, in: 0...32).tint(.accentColor)
                    }
                    HStack {
                        Text("Rotate").font(.caption)
                        Slider(value: $board.cards[idx].rotation, in: -0.5...0.5).tint(.accentColor)
                    }
                    Button("Delete Card", role: .destructive) { board.deleteSelected() }
                        .buttonStyle(.bordered)
                } else if let conn = board.selectedConnector, let idx = board.connectors.firstIndex(where: { $0.id == conn.id }) {
                    Text("Connector").font(.headline)
                    Picker("Routing", selection: $board.connectors[idx].routing) {
                        ForEach(ConnectorRouting.allCases) { r in Text(r.label).tag(r) }
                    }.pickerStyle(.segmented)
                    Toggle("Dashed", isOn: $board.connectors[idx].dashed)
                    Toggle("Arrowhead", isOn: $board.connectors[idx].showArrowHead)
                    TextField("Label", text: $board.connectors[idx].label).textFieldStyle(.roundedBorder)
                    Button("Delete Connector", role: .destructive) { board.deleteSelected() }
                        .buttonStyle(.bordered)
                } else if let item = board.selectedItem, let idx = board.items.firstIndex(where: { $0.id == item.id }) {
                    Text(item.kind.label).font(.headline)
                    if item.kind == .text || item.kind == .stickyNote || item.kind == .sectionFrame {
                        TextField("Text", text: $board.items[idx].text).textFieldStyle(.roundedBorder)
                    }
                    Button("Delete Item", role: .destructive) { board.deleteSelected() }
                        .buttonStyle(.bordered)
                }
            }
            .padding(14)
        }
    }

    // MARK: - Popovers

    private var canvasSettingsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Board Canvas").font(.headline)
            Picker("Background", selection: $board.background) {
                ForEach(BoardBackground.allCases) { b in Text(b.label).tag(b) }
            }.pickerStyle(.segmented)
            Divider()
            Text("Canvas Size").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Infinite") { board.canvasMode = .infinite }.buttonStyle(.bordered).controlSize(.small)
                Button("1920×1080") { board.canvasMode = .fixed(width: 1920, height: 1080) }.buttonStyle(.bordered).controlSize(.small)
                Button("1600×900") { board.canvasMode = .fixed(width: 1600, height: 900) }.buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private var exportPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Export Board").font(.headline)
            Picker("Format", selection: $exportFormat) {
                ForEach(BoardExportFormat.allCases) { f in Text(f.label).tag(f) }
            }.pickerStyle(.segmented)
            Picker("Scale", selection: $exportScale) {
                Text("1x").tag(1)
                Text("2x").tag(2)
            }.pickerStyle(.segmented)
            HStack {
                Text("Padding").font(.caption)
                Slider(value: $exportPadding, in: 0...120).tint(.accentColor)
                Text("\(Int(exportPadding))").font(.caption.monospaced())
            }
            Divider()
            HStack {
                Button("Save .board…") { saveBoardProject() }.buttonStyle(.bordered).controlSize(.small)
                Button("Open .board…") { openBoardProject() }.buttonStyle(.bordered).controlSize(.small)
            }
            Button("Export \(exportFormat.label)…") {
                showExportPopover = false
                exportBoardImage()
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .frame(width: 250)
    }

    // MARK: - Actions

    private func fitAll(in size: CGSize = CGSize(width: 960, height: 560)) {
        let b = board.contentBoundingRect(padding: 48)
        let sx = (size.width - 40) / max(b.width, 1)
        let sy = (size.height - 40) / max(b.height, 1)
        zoom = max(0.25, min(1.2, min(sx, sy)))
        panOffset = CGSize(width: -b.minX * zoom + 20, height: -b.minY * zoom + 20)
    }

    private func captureAndAddCard() {
        NSApp.hide(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if let img = ScreenshotCapture.capture(mode: .region) {
                board.addCard(image: img, autoConnectFromLast: board.captureSequenceActive)
                showToast("Added Capture")
            }
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func pasteCardFromClipboard() {
        if let img = NSImage(pasteboard: .general) {
            board.addCard(image: img, autoConnectFromLast: board.captureSequenceActive)
            showToast("Pasted Card")
        }
    }

    private func openImageFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let img = NSImage(contentsOf: url) {
                    board.addCard(image: img, autoConnectFromLast: board.captureSequenceActive)
                }
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for p in providers where p.canLoadObject(ofClass: URL.self) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url = url else { return }
                DispatchQueue.main.async {
                    if url.pathExtension.lowercased() == "board" {
                        if board.loadProject(from: url) { showToast("Opened \(url.lastPathComponent)") }
                    } else if let img = NSImage(contentsOf: url) {
                        board.addCard(image: img, autoConnectFromLast: board.captureSequenceActive)
                    }
                }
            }
            handled = true
        }
        return handled
    }

    private func copyBoard() {
        guard let img = BoardRenderer.renderImage(store: board, padding: exportPadding, scale: exportScale) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([img])
        showToast("Board Copied")
    }

    private func pinBoard() {
        guard let img = BoardRenderer.renderImage(store: board, padding: exportPadding, scale: exportScale),
              let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        ScreenshotOverlayController.shared.pinImage(img, on: screen)
        showToast("Board Pinned")
    }

    private func exportBoardImage() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Board.\(exportFormat.rawValue)"
        if panel.runModal() == .OK, let url = panel.url {
            if BoardRenderer.exportBoard(store: board, format: exportFormat, scale: exportScale, padding: exportPadding, to: url) {
                showToast("Exported \(url.lastPathComponent)")
            }
        }
    }

    private func saveBoardProject() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Untitled.board"
        if panel.runModal() == .OK, let url = panel.url {
            if board.saveProject(to: url) { showToast("Saved \(url.lastPathComponent)") }
        }
    }

    private func openBoardProject() {
        let panel = NSOpenPanel()
        if panel.runModal() == .OK, let url = panel.url {
            if board.loadProject(from: url) { showToast("Loaded \(url.lastPathComponent)") }
        }
    }

    private func showToast(_ msg: String) {
        toast = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if toast == msg { toast = nil }
        }
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if NSApp.keyWindow?.firstResponder is NSTextView { return event }
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if mods == [.command] {
                switch chars {
                case "z": board.undo(); return nil
                case "v": pasteCardFromClipboard(); return nil
                case "c": copyBoard(); return nil
                default: break
                }
            } else if mods == [.command, .shift], chars == "z" {
                board.redo(); return nil
            } else if event.keyCode == 51 || event.keyCode == 117 {
                board.deleteSelected(); return nil
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
    }
}
