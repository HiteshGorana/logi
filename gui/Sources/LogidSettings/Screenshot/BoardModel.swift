import AppKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

enum BoardCardFrame: String, CaseIterable, Identifiable, Codable {
    case none
    case macOSWindow
    case deviceFrame

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "None"
        case .macOSWindow: return "macOS Window"
        case .deviceFrame: return "Device Frame"
        }
    }
}

enum CardEdge: String, CaseIterable, Identifiable, Codable {
    case auto, top, bottom, left, right
    var id: String { rawValue }
}

enum ConnectorRouting: String, CaseIterable, Identifiable, Codable {
    case straight, elbow, curved
    var id: String { rawValue }
    var label: String {
        switch self {
        case .straight: return "Straight"
        case .elbow: return "Elbow"
        case .curved: return "Curved"
        }
    }
}

enum BoardItemKind: String, CaseIterable, Identifiable, Codable {
    case text
    case stickyNote
    case sectionFrame
    case rectangle
    case ellipse

    var id: String { rawValue }
    var label: String {
        switch self {
        case .text: return "Free Text"
        case .stickyNote: return "Sticky Note"
        case .sectionFrame: return "Section Frame"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        }
    }
}

enum BoardBackground: String, CaseIterable, Identifiable, Codable {
    case transparent
    case solid
    case grid
    case dots

    var id: String { rawValue }
    var label: String {
        switch self {
        case .transparent: return "Transparent"
        case .solid: return "Solid"
        case .grid: return "Grid"
        case .dots: return "Dots"
        }
    }
}

enum BoardCanvasMode: Equatable, Codable {
    case infinite
    case fixed(width: CGFloat, height: CGFloat)

    var label: String {
        switch self {
        case .infinite: return "Infinite"
        case .fixed(let w, let h): return "\(Int(w)) × \(Int(h))"
        }
    }
}

enum BoardTemplate: String, CaseIterable, Identifiable {
    case beforeAfter
    case stepFlow
    case compare2x2
    case timeline
    case storyboard

    var id: String { rawValue }
    var label: String {
        switch self {
        case .beforeAfter: return "Before / After"
        case .stepFlow: return "Step-by-Step Flow"
        case .compare2x2: return "Compare 2×2"
        case .timeline: return "Timeline"
        case .storyboard: return "Storyboard"
        }
    }
}

enum BoardAlignKind {
    case left, centerX, right, top, centerY, bottom
}

enum BoardAutoLayoutKind: String, CaseIterable, Identifiable {
    case row, column, grid, flow
    var id: String { rawValue }
    var label: String {
        switch self {
        case .row: return "Row"
        case .column: return "Column"
        case .grid: return "Grid"
        case .flow: return "Flow (with Arrows)"
        }
    }
}

enum BoardExportFormat: String, CaseIterable, Identifiable {
    case png, pdf, webp
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

struct BoardCard: Identifiable, Equatable {
    var id: UUID = UUID()
    var image: NSImage
    var frame: CGRect
    var rotation: CGFloat = 0
    var cropRect: CGRect? = nil // normalized 0..1
    var windowFrame: BoardCardFrame = .none
    var borderWidth: CGFloat = 1
    var borderColor: AnnotationColor = AnnotationColor(r: 1, g: 1, b: 1, a: 0.25)
    var shadowRadius: CGFloat = 14
    var caption: String = ""
    var stepBadge: Int? = nil
    var annotations: [Annotation] = []

    var aspectRatio: CGFloat {
        let sz = image.size
        guard sz.height > 0 else { return 1.5 }
        return sz.width / sz.height
    }

    func edgePoint(_ edge: CardEdge, toward other: CGPoint) -> CGPoint {
        let chosen: CardEdge
        if edge == .auto {
            let dx = other.x - frame.midX
            let dy = other.y - frame.midY
            if abs(dx) >= abs(dy) {
                chosen = dx >= 0 ? .right : .left
            } else {
                chosen = dy >= 0 ? .bottom : .top
            }
        } else {
            chosen = edge
        }
        switch chosen {
        case .top, .auto: return CGPoint(x: frame.midX, y: frame.minY)
        case .bottom: return CGPoint(x: frame.midX, y: frame.maxY)
        case .left: return CGPoint(x: frame.minX, y: frame.midY)
        case .right: return CGPoint(x: frame.maxX, y: frame.midY)
        }
    }

    static func == (lhs: BoardCard, rhs: BoardCard) -> Bool {
        lhs.id == rhs.id &&
        lhs.frame == rhs.frame &&
        lhs.rotation == rhs.rotation &&
        lhs.cropRect == rhs.cropRect &&
        lhs.windowFrame == rhs.windowFrame &&
        lhs.borderWidth == rhs.borderWidth &&
        lhs.borderColor == rhs.borderColor &&
        lhs.shadowRadius == rhs.shadowRadius &&
        lhs.caption == rhs.caption &&
        lhs.stepBadge == rhs.stepBadge &&
        lhs.annotations == rhs.annotations
    }
}

struct BoardConnector: Identifiable, Equatable, Codable {
    var id: UUID = UUID()
    var fromCardID: UUID
    var fromEdge: CardEdge = .auto
    var toCardID: UUID
    var toEdge: CardEdge = .auto
    var routing: ConnectorRouting = .curved
    var dashed: Bool = false
    var showArrowHead: Bool = true
    var colorR: CGFloat = 0.0
    var colorG: CGFloat = 0.48
    var colorB: CGFloat = 1.0
    var lineWidth: CGFloat = 3
    var label: String = ""

    var color: AnnotationColor {
        get { AnnotationColor(r: colorR, g: colorG, b: colorB, a: 1.0) }
        set { colorR = newValue.r; colorG = newValue.g; colorB = newValue.b }
    }
}

struct BoardItem: Identifiable, Equatable, Codable {
    var id: UUID = UUID()
    var kind: BoardItemKind
    var rect: CGRect
    var text: String = ""
    var colorR: CGFloat = 1.0
    var colorG: CGFloat = 0.85
    var colorB: CGFloat = 0.25
    var colorA: CGFloat = 1.0
    var fontSize: CGFloat = 15

    var color: AnnotationColor {
        get { AnnotationColor(r: colorR, g: colorG, b: colorB, a: colorA) }
        set { colorR = newValue.r; colorG = newValue.g; colorB = newValue.b; colorA = newValue.a }
    }
}

fileprivate struct BoardSnapshot: Equatable {
    var cards: [BoardCard]
    var connectors: [BoardConnector]
    var items: [BoardItem]
}

// Codable project wrapper for .board save/reopen
private struct BoardProjectFile: Codable {
    struct SavedCard: Codable {
        var id: UUID
        var pngBase64: String
        var frame: CGRect
        var rotation: CGFloat
        var cropRect: CGRect?
        var windowFrame: BoardCardFrame
        var borderWidth: CGFloat
        var shadowRadius: CGFloat
        var caption: String
        var stepBadge: Int?
    }
    var version: Int = 1
    var background: BoardBackground
    var canvasMode: BoardCanvasMode
    var cards: [SavedCard]
    var connectors: [BoardConnector]
    var items: [BoardItem]
}

@MainActor
final class BoardStore: ObservableObject {
    @Published var cards: [BoardCard] = []
    @Published var connectors: [BoardConnector] = []
    @Published var items: [BoardItem] = []

    @Published var selectedCardIDs: Set<UUID> = []
    @Published var selectedConnectorID: UUID? = nil
    @Published var selectedItemID: UUID? = nil

    @Published var background: BoardBackground = .dots
    @Published var backgroundColor: AnnotationColor = AnnotationColor(r: 0.13, g: 0.14, b: 0.16, a: 1.0)
    @Published var canvasMode: BoardCanvasMode = .infinite
    @Published var captureSequenceActive: Bool = false

    @Published private(set) var canUndo: Bool = false
    @Published private(set) var canRedo: Bool = false

    private var undoStack: [BoardSnapshot] = []
    private var redoStack: [BoardSnapshot] = []
    private var pendingSnapshot: BoardSnapshot? = nil

    var selectedCard: BoardCard? {
        guard let id = selectedCardIDs.first else { return nil }
        return cards.first(where: { $0.id == id })
    }

    var selectedConnector: BoardConnector? {
        guard let id = selectedConnectorID else { return nil }
        return connectors.first(where: { $0.id == id })
    }

    var selectedItem: BoardItem? {
        guard let id = selectedItemID else { return nil }
        return items.first(where: { $0.id == id })
    }

    private func currentSnapshot() -> BoardSnapshot {
        BoardSnapshot(cards: cards, connectors: connectors, items: items)
    }

    fileprivate func pushUndo(_ snap: BoardSnapshot? = nil) {
        let s = snap ?? currentSnapshot()
        if undoStack.last == s { return }
        undoStack.append(s)
        if undoStack.count > 80 { undoStack.removeFirst() }
        redoStack.removeAll()
        syncUndoFlags()
    }

    func beginInteractiveEdit() {
        if pendingSnapshot == nil {
            pendingSnapshot = currentSnapshot()
        }
    }

    func commitInteractiveEdit() {
        if let snap = pendingSnapshot {
            if snap != currentSnapshot() {
                pushUndo(snap)
            }
            pendingSnapshot = nil
        }
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(currentSnapshot())
        cards = prev.cards
        connectors = prev.connectors
        items = prev.items
        syncUndoFlags()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(currentSnapshot())
        cards = next.cards
        connectors = next.connectors
        items = next.items
        syncUndoFlags()
    }

    private func syncUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    func clearSelection() {
        selectedCardIDs.removeAll()
        selectedConnectorID = nil
        selectedItemID = nil
    }

    func selectCard(_ id: UUID, additive: Bool = false) {
        selectedConnectorID = nil
        selectedItemID = nil
        if additive {
            if selectedCardIDs.contains(id) { selectedCardIDs.remove(id) }
            else { selectedCardIDs.insert(id) }
        } else {
            selectedCardIDs = [id]
        }
    }

    @discardableResult
    func addCard(image: NSImage, annotations: [Annotation] = [], caption: String = "", autoConnectFromLast: Bool = false) -> UUID {
        pushUndo()
        let maxW: CGFloat = 420
        let scale = image.size.width > maxW ? (maxW / max(image.size.width, 1)) : 1.0
        let w = max(140, (image.size.width * scale).rounded())
        let h = max(90, (image.size.height * scale).rounded())
        let origin: CGPoint
        if let last = cards.last {
            origin = CGPoint(x: last.frame.maxX + 64, y: last.frame.minY)
        } else {
            origin = CGPoint(x: 80, y: 80)
        }
        let stepNum = (autoConnectFromLast || captureSequenceActive) ? (cards.count + 1) : nil
        let card = BoardCard(
            image: image,
            frame: CGRect(origin: origin, size: CGSize(width: w, height: h)),
            caption: caption,
            stepBadge: stepNum,
            annotations: annotations
        )
        let prevID = cards.last?.id
        cards.append(card)
        if (autoConnectFromLast || captureSequenceActive), let prev = prevID {
            connectors.append(BoardConnector(fromCardID: prev, fromEdge: .right, toCardID: card.id, toEdge: .left, routing: .curved))
        }
        selectCard(card.id)
        return card.id
    }

    func addConnector(from: UUID, fromEdge: CardEdge, to: UUID, toEdge: CardEdge) {
        guard from != to else { return }
        pushUndo()
        let conn = BoardConnector(fromCardID: from, fromEdge: fromEdge, toCardID: to, toEdge: toEdge)
        connectors.append(conn)
        clearSelection()
        selectedConnectorID = conn.id
    }

    func addItem(_ kind: BoardItemKind, at origin: CGPoint = CGPoint(x: 120, y: 120)) {
        pushUndo()
        let item: BoardItem
        switch kind {
        case .text:
            item = BoardItem(kind: .text, rect: CGRect(x: origin.x, y: origin.y, width: 200, height: 40), text: "Heading", colorR: 1, colorG: 1, colorB: 1, colorA: 1, fontSize: 18)
        case .stickyNote:
            item = BoardItem(kind: .stickyNote, rect: CGRect(x: origin.x, y: origin.y, width: 180, height: 140), text: "Note…", colorR: 1.0, colorG: 0.89, colorB: 0.42, colorA: 1, fontSize: 13.5)
        case .sectionFrame:
            item = BoardItem(kind: .sectionFrame, rect: CGRect(x: origin.x, y: origin.y, width: 460, height: 320), text: "Section", colorR: 0.0, colorG: 0.48, colorB: 1.0, colorA: 0.12, fontSize: 13)
        case .rectangle:
            item = BoardItem(kind: .rectangle, rect: CGRect(x: origin.x, y: origin.y, width: 160, height: 100), text: "", colorR: 0.0, colorG: 0.48, colorB: 1.0, colorA: 1.0)
        case .ellipse:
            item = BoardItem(kind: .ellipse, rect: CGRect(x: origin.x, y: origin.y, width: 120, height: 120), text: "", colorR: 1.0, colorG: 0.35, colorB: 0.3, colorA: 1.0)
        }
        items.append(item)
        clearSelection()
        selectedItemID = item.id
    }

    func deleteSelected() {
        if !selectedCardIDs.isEmpty {
            pushUndo()
            let ids = selectedCardIDs
            cards.removeAll { ids.contains($0.id) }
            connectors.removeAll { ids.contains($0.fromCardID) || ids.contains($0.toCardID) }
            selectedCardIDs.removeAll()
        } else if let cid = selectedConnectorID {
            pushUndo()
            connectors.removeAll { $0.id == cid }
            selectedConnectorID = nil
        } else if let iid = selectedItemID {
            pushUndo()
            items.removeAll { $0.id == iid }
            selectedItemID = nil
        }
    }

    // MARK: - Arrange & Auto-Layout

    func alignSelected(_ kind: BoardAlignKind) {
        let idxs = cards.indices.filter { selectedCardIDs.contains(cards[$0].id) }
        guard idxs.count >= 2 else { return }
        pushUndo()
        let frames = idxs.map { cards[$0].frame }
        switch kind {
        case .left:
            let v = frames.map(\.minX).min() ?? 0
            for i in idxs { cards[i].frame.origin.x = v }
        case .centerX:
            let v = frames.map(\.midX).reduce(0, +) / CGFloat(frames.count)
            for i in idxs { cards[i].frame.origin.x = v - cards[i].frame.width / 2 }
        case .right:
            let v = frames.map(\.maxX).max() ?? 0
            for i in idxs { cards[i].frame.origin.x = v - cards[i].frame.width }
        case .top:
            let v = frames.map(\.minY).min() ?? 0
            for i in idxs { cards[i].frame.origin.y = v }
        case .centerY:
            let v = frames.map(\.midY).reduce(0, +) / CGFloat(frames.count)
            for i in idxs { cards[i].frame.origin.y = v - cards[i].frame.height / 2 }
        case .bottom:
            let v = frames.map(\.maxY).max() ?? 0
            for i in idxs { cards[i].frame.origin.y = v - cards[i].frame.height }
        }
    }

    func distributeSelected(horizontal: Bool) {
        let idxs = cards.indices.filter { selectedCardIDs.contains(cards[$0].id) }
        guard idxs.count >= 3 else { return }
        pushUndo()
        let sorted = idxs.sorted {
            horizontal ? cards[$0].frame.minX < cards[$1].frame.minX : cards[$0].frame.minY < cards[$1].frame.minY
        }
        if horizontal {
            let firstX = cards[sorted.first!].frame.minX
            let lastMaxX = cards[sorted.last!].frame.maxX
            let totalW = sorted.map { cards[$0].frame.width }.reduce(0, +)
            let gap = max(16, (lastMaxX - firstX - totalW) / CGFloat(sorted.count - 1))
            var x = firstX
            for i in sorted {
                cards[i].frame.origin.x = x
                x += cards[i].frame.width + gap
            }
        } else {
            let firstY = cards[sorted.first!].frame.minY
            let lastMaxY = cards[sorted.last!].frame.maxY
            let totalH = sorted.map { cards[$0].frame.height }.reduce(0, +)
            let gap = max(16, (lastMaxY - firstY - totalH) / CGFloat(sorted.count - 1))
            var y = firstY
            for i in sorted {
                cards[i].frame.origin.y = y
                y += cards[i].frame.height + gap
            }
        }
    }

    func matchWidthSelected() {
        let idxs = cards.indices.filter { selectedCardIDs.contains(cards[$0].id) }
        guard idxs.count >= 2 else { return }
        pushUndo()
        let targetW = cards[idxs[0]].frame.width
        for i in idxs {
            let ratio = cards[i].aspectRatio
            cards[i].frame.size = CGSize(width: targetW, height: (targetW / max(ratio, 0.1)).rounded())
        }
    }

    func autoLayout(_ kind: BoardAutoLayoutKind) {
        guard !cards.isEmpty else { return }
        pushUndo()
        let gap: CGFloat = 56
        let startX: CGFloat = 80
        let startY: CGFloat = 80
        switch kind {
        case .row:
            var x = startX
            for i in cards.indices {
                cards[i].frame.origin = CGPoint(x: x, y: startY)
                x += cards[i].frame.width + gap
            }
        case .column:
            var y = startY
            for i in cards.indices {
                cards[i].frame.origin = CGPoint(x: startX, y: y)
                y += cards[i].frame.height + gap
            }
        case .grid:
            let cols = max(2, Int(ceil(sqrt(Double(cards.count)))))
            let cellW = (cards.map(\.frame.width).max() ?? 360) + gap
            let cellH = (cards.map(\.frame.height).max() ?? 240) + gap
            for i in cards.indices {
                let r = i / cols
                let c = i % cols
                cards[i].frame.origin = CGPoint(x: startX + CGFloat(c) * cellW, y: startY + CGFloat(r) * cellH)
            }
        case .flow:
            var x = startX
            connectors.removeAll()
            for i in cards.indices {
                cards[i].frame.origin = CGPoint(x: x, y: startY)
                cards[i].stepBadge = i + 1
                x += cards[i].frame.width + gap + 24
                if i > 0 {
                    connectors.append(BoardConnector(
                        fromCardID: cards[i - 1].id, fromEdge: .right,
                        toCardID: cards[i].id, toEdge: .left,
                        routing: .straight
                    ))
                }
            }
        }
    }

    func applyTemplate(_ template: BoardTemplate) {
        pushUndo()
        items.removeAll()
        connectors.removeAll()
        switch template {
        case .beforeAfter:
            items.append(BoardItem(kind: .text, rect: CGRect(x: 80, y: 36, width: 160, height: 32), text: "Before", colorR: 1, colorG: 0.4, colorB: 0.35, colorA: 1, fontSize: 18))
            items.append(BoardItem(kind: .text, rect: CGRect(x: 560, y: 36, width: 160, height: 32), text: "After", colorR: 0.25, colorG: 0.85, colorB: 0.45, colorA: 1, fontSize: 18))
            if cards.count >= 1 { cards[0].frame.origin = CGPoint(x: 80, y: 80); cards[0].caption = "Before" }
            if cards.count >= 2 {
                cards[1].frame.origin = CGPoint(x: 560, y: 80); cards[1].caption = "After"
                connectors.append(BoardConnector(fromCardID: cards[0].id, fromEdge: .right, toCardID: cards[1].id, toEdge: .left, routing: .straight, label: "→"))
            }
        case .stepFlow:
            autoLayout(.flow)
        case .compare2x2:
            let titles = ["Option A", "Option B", "Option C", "Option D"]
            for i in 0..<min(4, cards.count) {
                let r = i / 2, c = i % 2
                cards[i].frame.origin = CGPoint(x: 80 + CGFloat(c) * 480, y: 80 + CGFloat(r) * 340)
                cards[i].caption = titles[i]
            }
        case .timeline:
            var x: CGFloat = 80
            for i in cards.indices {
                cards[i].frame.origin = CGPoint(x: x, y: i % 2 == 0 ? 80 : 220)
                cards[i].stepBadge = i + 1
                if i > 0 {
                    connectors.append(BoardConnector(fromCardID: cards[i - 1].id, fromEdge: .right, toCardID: cards[i].id, toEdge: .left, routing: .elbow))
                }
                x += cards[i].frame.width + 72
            }
        case .storyboard:
            items.append(BoardItem(kind: .sectionFrame, rect: CGRect(x: 48, y: 40, width: max(920, CGFloat(cards.count) * 440), height: 420), text: "Storyboard", colorR: 0.45, colorG: 0.55, colorB: 1.0, colorA: 0.12, fontSize: 14))
            autoLayout(.row)
            for i in cards.indices {
                cards[i].frame.origin.y = 96
                if cards[i].caption.isEmpty { cards[i].caption = "Scene \(i + 1)" }
            }
        }
    }

    // MARK: - .board Save / Load

    func saveProject(to url: URL) -> Bool {
        let savedCards: [BoardProjectFile.SavedCard] = cards.compactMap { card in
            guard let tiff = card.image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return nil }
            return BoardProjectFile.SavedCard(
                id: card.id,
                pngBase64: png.base64EncodedString(),
                frame: card.frame,
                rotation: card.rotation,
                cropRect: card.cropRect,
                windowFrame: card.windowFrame,
                borderWidth: card.borderWidth,
                shadowRadius: card.shadowRadius,
                caption: card.caption,
                stepBadge: card.stepBadge
            )
        }
        let proj = BoardProjectFile(
            background: background,
            canvasMode: canvasMode,
            cards: savedCards,
            connectors: connectors,
            items: items
        )
        do {
            let data = try JSONEncoder().encode(proj)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    func loadProject(from url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let proj = try? JSONDecoder().decode(BoardProjectFile.self, from: data) else { return false }
        pushUndo()
        background = proj.background
        canvasMode = proj.canvasMode
        cards = proj.cards.compactMap { sc in
            guard let imgData = Data(base64Encoded: sc.pngBase64),
                  let img = NSImage(data: imgData) else { return nil }
            return BoardCard(
                id: sc.id, image: img, frame: sc.frame, rotation: sc.rotation,
                cropRect: sc.cropRect, windowFrame: sc.windowFrame,
                borderWidth: sc.borderWidth, shadowRadius: sc.shadowRadius,
                caption: sc.caption, stepBadge: sc.stepBadge
            )
        }
        connectors = proj.connectors
        items = proj.items
        clearSelection()
        return true
    }

    func contentBoundingRect(padding: CGFloat = 48) -> CGRect {
        var union: CGRect? = nil
        for c in cards {
            let r = c.caption.isEmpty ? c.frame : CGRect(x: c.frame.minX, y: c.frame.minY, width: c.frame.width, height: c.frame.height + 28)
            union = union?.union(r) ?? r
        }
        for item in items {
            union = union?.union(item.rect) ?? item.rect
        }
        if case .fixed(let w, let h) = canvasMode {
            return CGRect(x: 0, y: 0, width: w, height: h)
        }
        let base = union ?? CGRect(x: 0, y: 0, width: 800, height: 600)
        return base.insetBy(dx: -padding, dy: -padding)
    }
}

enum BoardRenderer {
    @MainActor
    static func renderImage(store: BoardStore, region: CGRect? = nil, padding: CGFloat = 48, scale: Int = 2) -> NSImage? {
        let bounds = region ?? store.contentBoundingRect(padding: padding)
        let s = CGFloat(max(1, scale))
        let pxW = max(1, Int((bounds.width * s).rounded()))
        let pxH = max(1, Int((bounds.height * s).rounded()))
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Flip to top-left origin
        ctx.translateBy(x: 0, y: CGFloat(pxH))
        ctx.scaleBy(x: s, y: -s)
        ctx.translateBy(x: -bounds.minX, y: -bounds.minY)

        // Background
        switch store.background {
        case .transparent:
            break
        case .solid, .grid, .dots:
            ctx.setFillColor(store.backgroundColor.cgColor)
            ctx.fill(bounds)
            if store.background == .grid {
                ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.08))
                ctx.setLineWidth(1)
                let step: CGFloat = 24
                let sx = floor(bounds.minX / step) * step
                let sy = floor(bounds.minY / step) * step
                for x in stride(from: sx, through: bounds.maxX, by: step) {
                    ctx.move(to: CGPoint(x: x, y: bounds.minY))
                    ctx.addLine(to: CGPoint(x: x, y: bounds.maxY))
                }
                for y in stride(from: sy, through: bounds.maxY, by: step) {
                    ctx.move(to: CGPoint(x: bounds.minX, y: y))
                    ctx.addLine(to: CGPoint(x: bounds.maxX, y: y))
                }
                ctx.strokePath()
            } else if store.background == .dots {
                ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
                let step: CGFloat = 24
                let sx = floor(bounds.minX / step) * step
                let sy = floor(bounds.minY / step) * step
                for x in stride(from: sx, through: bounds.maxX, by: step) {
                    for y in stride(from: sy, through: bounds.maxY, by: step) {
                        ctx.fillEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                    }
                }
            }
        }

        // Section frames behind cards
        for item in store.items where item.kind == .sectionFrame {
            drawItem(item, in: ctx)
        }

        // Cards
        for card in store.cards {
            drawCard(card, in: ctx)
        }

        // Connectors
        for conn in store.connectors {
            drawConnector(conn, cards: store.cards, in: ctx)
        }

        // Foreground items
        for item in store.items where item.kind != .sectionFrame {
            drawItem(item, in: ctx)
        }

        guard let cg = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cg, size: bounds.size)
    }

    private static func drawCard(_ card: BoardCard, in ctx: CGContext) {
        ctx.saveGState()
        let center = CGPoint(x: card.frame.midX, y: card.frame.midY)
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: card.rotation)
        ctx.translateBy(x: -center.x, y: -center.y)

        let titleH: CGFloat = card.windowFrame == .macOSWindow ? 24 : 0
        let outerRect = CGRect(x: card.frame.minX, y: card.frame.minY - titleH, width: card.frame.width, height: card.frame.height + titleH)
        let cr: CGFloat = card.windowFrame == .deviceFrame ? 16 : 8
        let path = CGPath(roundedRect: outerRect, cornerWidth: cr, cornerHeight: cr, transform: nil)

        if card.shadowRadius > 0 {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: card.shadowRadius, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35))
            ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.12, alpha: 1))
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()

        if card.windowFrame == .macOSWindow {
            ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.2, blue: 0.22, alpha: 1))
            ctx.fill(CGRect(x: outerRect.minX, y: outerRect.minY, width: outerRect.width, height: titleH))
            let dots: [CGColor] = [
                CGColor(srgbRed: 1, green: 0.37, blue: 0.34, alpha: 1),
                CGColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 1),
                CGColor(srgbRed: 0.15, green: 0.79, blue: 0.25, alpha: 1)
            ]
            for (i, dc) in dots.enumerated() {
                ctx.setFillColor(dc)
                ctx.fillEllipse(in: CGRect(x: outerRect.minX + 10 + CGFloat(i) * 14, y: outerRect.minY + 7, width: 9, height: 9))
            }
        }

        if let cg = card.image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.saveGState()
            ctx.translateBy(x: card.frame.minX, y: card.frame.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(cg, in: CGRect(origin: .zero, size: card.frame.size))
            ctx.restoreGState()
        }

        // Per-card annotations scaled into card.frame
        if !card.annotations.isEmpty && card.image.size.width > 0 && card.image.size.height > 0 {
            ctx.saveGState()
            ctx.translateBy(x: card.frame.minX, y: card.frame.minY)
            ctx.scaleBy(x: card.frame.width / card.image.size.width, y: card.frame.height / card.image.size.height)
            for ann in card.annotations where !ann.isHidden {
                AnnotationRenderer.draw(ann, in: ctx, baseImage: card.image)
            }
            ctx.restoreGState()
        }
        ctx.restoreGState()

        if card.borderWidth > 0 {
            ctx.setStrokeColor(card.borderColor.cgColor)
            ctx.setLineWidth(card.borderWidth)
            ctx.addPath(path)
            ctx.strokePath()
        }

        if let badge = card.stepBadge {
            let br = CGRect(x: outerRect.minX - 10, y: outerRect.minY - 10, width: 26, height: 26)
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1))
            ctx.fillEllipse(in: br)
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: NSColor.white]
            let s = "\(badge)" as NSString
            let sz = s.size(withAttributes: attrs)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            s.draw(at: CGPoint(x: br.midX - sz.width / 2, y: br.midY - sz.height / 2), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }

        if !card.caption.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.9)]
            let s = card.caption as NSString
            let sz = s.size(withAttributes: attrs)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            s.draw(at: CGPoint(x: card.frame.midX - sz.width / 2, y: card.frame.maxY + 8), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }

        ctx.restoreGState()
    }

    private static func drawConnector(_ conn: BoardConnector, cards: [BoardCard], in ctx: CGContext) {
        guard let fromCard = cards.first(where: { $0.id == conn.fromCardID }),
              let toCard = cards.first(where: { $0.id == conn.toCardID }) else { return }
        let a = fromCard.edgePoint(conn.fromEdge, toward: CGPoint(x: toCard.frame.midX, y: toCard.frame.midY))
        let b = toCard.edgePoint(conn.toEdge, toward: CGPoint(x: fromCard.frame.midX, y: fromCard.frame.midY))

        ctx.saveGState()
        ctx.setStrokeColor(conn.color.cgColor)
        ctx.setLineWidth(conn.lineWidth)
        ctx.setLineCap(.round)
        if conn.dashed {
            ctx.setLineDash(phase: 0, lengths: [8, 6])
        }

        var endAngle = atan2(b.y - a.y, b.x - a.x)
        var midPt = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)

        ctx.beginPath()
        ctx.move(to: a)
        switch conn.routing {
        case .straight:
            ctx.addLine(to: b)
        case .elbow:
            let mx = (a.x + b.x) / 2
            ctx.addLine(to: CGPoint(x: mx, y: a.y))
            ctx.addLine(to: CGPoint(x: mx, y: b.y))
            ctx.addLine(to: b)
            endAngle = atan2(0, b.x - mx)
            midPt = CGPoint(x: mx, y: (a.y + b.y) / 2)
        case .curved:
            let ctrl = CGPoint(x: (a.x + b.x) / 2, y: min(a.y, b.y) - 36)
            ctx.addQuadCurve(to: b, control: ctrl)
            endAngle = atan2(b.y - ctrl.y, b.x - ctrl.x)
            midPt = CGPoint(x: 0.25 * a.x + 0.5 * ctrl.x + 0.25 * b.x, y: 0.25 * a.y + 0.5 * ctrl.y + 0.25 * b.y)
        }
        ctx.strokePath()

        if conn.showArrowHead {
            ctx.setLineDash(phase: 0, lengths: [])
            ctx.setFillColor(conn.color.cgColor)
            let len: CGFloat = 12
            let ang: CGFloat = .pi / 6
            let p1 = CGPoint(x: b.x - len * cos(endAngle - ang), y: b.y - len * sin(endAngle - ang))
            let p2 = CGPoint(x: b.x - len * cos(endAngle + ang), y: b.y - len * sin(endAngle + ang))
            ctx.beginPath()
            ctx.move(to: b)
            ctx.addLine(to: p1)
            ctx.addLine(to: p2)
            ctx.closePath()
            ctx.fillPath()
        }

        if !conn.label.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white]
            let s = conn.label as NSString
            let sz = s.size(withAttributes: attrs)
            let bg = CGRect(x: midPt.x - sz.width / 2 - 6, y: midPt.y - sz.height / 2 - 3, width: sz.width + 12, height: sz.height + 6)
            ctx.setFillColor(conn.color.cgColor)
            ctx.addPath(CGPath(roundedRect: bg, cornerWidth: 6, cornerHeight: 6, transform: nil))
            ctx.fillPath()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            s.draw(at: CGPoint(x: bg.minX + 6, y: bg.minY + 3), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }
        ctx.restoreGState()
    }

    private static func drawItem(_ item: BoardItem, in ctx: CGContext) {
        ctx.saveGState()
        switch item.kind {
        case .sectionFrame:
            let p = CGPath(roundedRect: item.rect, cornerWidth: 12, cornerHeight: 12, transform: nil)
            ctx.setFillColor(item.color.cgColor)
            ctx.addPath(p)
            ctx.fillPath()
            ctx.setStrokeColor(item.color.withAlpha(0.55).cgColor)
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [6, 4])
            ctx.addPath(p)
            ctx.strokePath()
            if !item.text.isEmpty {
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: item.fontSize, weight: .semibold), .foregroundColor: NSColor.white]
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
                (item.text as NSString).draw(at: CGPoint(x: item.rect.minX + 12, y: item.rect.minY + 8), withAttributes: attrs)
                NSGraphicsContext.restoreGraphicsState()
            }
        case .stickyNote:
            let p = CGPath(roundedRect: item.rect, cornerWidth: 8, cornerHeight: 8, transform: nil)
            ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 10, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.25))
            ctx.setFillColor(item.color.cgColor)
            ctx.addPath(p)
            ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: item.fontSize, weight: .medium), .foregroundColor: NSColor.black.withAlphaComponent(0.88)]
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            (item.text as NSString).draw(in: item.rect.insetBy(dx: 10, dy: 10), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        case .text:
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: item.fontSize, weight: .bold), .foregroundColor: NSColor(cgColor: item.color.cgColor) ?? NSColor.white]
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            (item.text as NSString).draw(in: item.rect, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        case .rectangle:
            let p = CGPath(roundedRect: item.rect, cornerWidth: 8, cornerHeight: 8, transform: nil)
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(2.5)
            ctx.addPath(p)
            ctx.strokePath()
        case .ellipse:
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(2.5)
            ctx.strokeEllipse(in: item.rect)
        }
        ctx.restoreGState()
    }

    @MainActor
    static func exportBoard(store: BoardStore, format: BoardExportFormat, scale: Int, padding: CGFloat, to url: URL) -> Bool {
        guard let img = renderImage(store: store, padding: padding, scale: scale) else { return false }
        switch format {
        case .pdf:
            let bounds = CGRect(origin: .zero, size: img.size)
            guard let consumer = CGDataConsumer(url: url as CFURL),
                  var mediaBox = Optional(bounds),
                  let pdfCtx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil),
                  let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
            pdfCtx.beginPDFPage(nil)
            pdfCtx.draw(cg, in: bounds)
            pdfCtx.endPDFPage()
            pdfCtx.closePDF()
            return true
        case .png, .webp:
            guard let tiff = img.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let data = rep.representation(using: .png, properties: [:]) else { return false }
            do {
                try data.write(to: url, options: .atomic)
                return true
            } catch {
                return false
            }
        }
    }
}
