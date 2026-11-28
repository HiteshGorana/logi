import AppKit
import CoreGraphics
import SwiftUI

enum AnnotationTool: String, CaseIterable, Identifiable {
    case select
    case arrow
    case line
    case rectangle
    case ellipse
    case freehand
    case highlighter
    case text
    case step
    case blur
    case spotlight
    case crop

    var id: String { rawValue }

    var label: String {
        switch self {
        case .select: return "Select"
        case .arrow: return "Arrow"
        case .line: return "Line"
        case .rectangle: return "Rect"
        case .ellipse: return "Ellipse"
        case .freehand: return "Pen"
        case .highlighter: return "Highlight"
        case .text: return "Text"
        case .step: return "Step"
        case .blur: return "Blur"
        case .spotlight: return "Spotlight"
        case .crop: return "Crop"
        }
    }

    var systemImage: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .freehand: return "scribble.variable"
        case .highlighter: return "highlighter"
        case .text: return "textformat"
        case .step: return "1.circle"
        case .blur: return "checkerboard.rectangle"
        case .spotlight: return "sun.max"
        case .crop: return "crop"
        }
    }

    var shortcutKey: String {
        switch self {
        case .select: return "V"
        case .arrow: return "A"
        case .line: return "L"
        case .rectangle: return "R"
        case .ellipse: return "O"
        case .freehand: return "P"
        case .highlighter: return "H"
        case .text: return "T"
        case .step: return "N"
        case .blur: return "B"
        case .spotlight: return "S"
        case .crop: return "C"
        }
    }

    static let toolGroups: [[AnnotationTool]] = [
        [.select],
        [.arrow, .line, .rectangle, .ellipse],
        [.freehand, .highlighter, .text, .step],
        [.blur, .spotlight, .crop]
    ]
}

enum StrokeStyleKind: String, CaseIterable, Identifiable, Equatable {
    case solid
    case dashed
    case dotted

    var id: String { rawValue }

    var label: String {
        switch self {
        case .solid: return "Solid"
        case .dashed: return "Dashed"
        case .dotted: return "Dotted"
        }
    }

    func dashPattern(for lineWidth: CGFloat) -> [CGFloat] {
        let w = max(lineWidth, 1.5)
        switch self {
        case .solid: return []
        case .dashed: return [w * 3.0, w * 2.0]
        case .dotted: return [w * 0.2, w * 2.0]
        }
    }
}

enum ArrowHeadStyle: String, CaseIterable, Identifiable, Equatable {
    case filled
    case open
    case doubleHead
    case curved

    var id: String { rawValue }
    var label: String {
        switch self {
        case .filled: return "Filled"
        case .open: return "Open"
        case .doubleHead: return "Both"
        case .curved: return "Curved"
        }
    }
}

enum BlurMode: String, CaseIterable, Identifiable, Equatable {
    case pixelate
    case blur
    case solid

    var id: String { rawValue }
    var label: String {
        switch self {
        case .pixelate: return "Pixelate"
        case .blur: return "Blur"
        case .solid: return "Solid"
        }
    }
}

enum StepStyle: String, CaseIterable, Identifiable, Equatable, Codable {
    case filled
    case ring
    case square
    case pill

    var id: String { rawValue }
    var label: String {
        switch self {
        case .filled: return "Filled"
        case .ring: return "Ring"
        case .square: return "Square"
        case .pill: return "Pill"
        }
    }
}

enum StepFormat: String, CaseIterable, Identifiable, Equatable, Codable {
    case numbers
    case letters
    case roman

    var id: String { rawValue }
    var label: String {
        switch self {
        case .numbers: return "123"
        case .letters: return "ABC"
        case .roman: return "I·II"
        }
    }

    func format(_ n: Int) -> String {
        let val = max(1, n)
        switch self {
        case .numbers:
            return "\(val)"
        case .letters:
            var v = val
            var out = ""
            while v > 0 {
                let rem = (v - 1) % 26
                if let scalar = UnicodeScalar(65 + rem) {
                    out = String(Character(scalar)) + out
                }
                v = (v - 1) / 26
            }
            return out
        case .roman:
            let table: [(Int, String)] = [
                (1000, "M"), (900, "CM"), (500, "D"), (400, "CD"),
                (100, "C"), (90, "XC"), (50, "L"), (40, "XL"),
                (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")
            ]
            var v = min(val, 3999)
            var out = ""
            for (num, sym) in table {
                while v >= num {
                    out += sym
                    v -= num
                }
            }
            return out
        }
    }
}

enum TextAlignKind: String, CaseIterable, Identifiable, Equatable {
    case left
    case center
    case right

    var id: String { rawValue }
    var systemImage: String {
        switch self {
        case .left: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .right: return "text.alignright"
        }
    }
    var nsAlignment: NSTextAlignment {
        switch self {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }
}

enum AnnotationFontStyle: String, CaseIterable, Identifiable, Equatable {
    case system
    case rounded
    case mono

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Sans"
        case .rounded: return "Rounded"
        case .mono: return "Mono"
        }
    }

    func nsFont(size: CGFloat, bold: Bool = true, italic: Bool = false) -> NSFont {
        let weight: NSFont.Weight = bold ? .bold : .regular
        var base: NSFont
        switch self {
        case .system:
            base = NSFont.systemFont(ofSize: size, weight: weight)
        case .rounded:
            let sys = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = sys.fontDescriptor.withDesign(.rounded),
               let f = NSFont(descriptor: desc, size: size) {
                base = f
            } else {
                base = sys
            }
        case .mono:
            base = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        }
        if italic {
            let desc = base.fontDescriptor.withSymbolicTraits(.italic)
            if let f = NSFont(descriptor: desc, size: size) {
                return f
            }
        }
        return base
    }
}

enum CropAspect: String, CaseIterable, Identifiable {
    case free
    case r16x9
    case r4x3
    case square

    var id: String { rawValue }
    var label: String {
        switch self {
        case .free: return "Free"
        case .r16x9: return "16:9"
        case .r4x3: return "4:3"
        case .square: return "1:1"
        }
    }
    var ratio: CGFloat? {
        switch self {
        case .free: return nil
        case .r16x9: return 16.0 / 9.0
        case .r4x3: return 4.0 / 3.0
        case .square: return 1.0
        }
    }
}

enum BeautifyBackground: String, CaseIterable, Identifiable {
    case none
    case solid
    case sunset
    case ocean
    case midnight
    case mint

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "None"
        case .solid: return "Solid"
        case .sunset: return "Sunset"
        case .ocean: return "Ocean"
        case .midnight: return "Midnight"
        case .mint: return "Mint"
        }
    }
}

struct BeautifyConfig: Equatable {
    var background: BeautifyBackground = .none
    var solidColor: AnnotationColor = AnnotationColor(r: 0.14, g: 0.16, b: 0.22, a: 1.0)
    var padding: CGFloat = 36
    var cornerRadius: CGFloat = 12
    var shadowRadius: CGFloat = 24
    var showWindowFrame: Bool = false

    var isEnabled: Bool { background != .none }
}

enum ExportFormat: String, CaseIterable, Identifiable {
    case png
    case jpg
    case webp

    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

struct ExportConfig: Equatable {
    var format: ExportFormat = .png
    var scale: Int = 2
    var filename: String = ""
    var copyAndClose: Bool = false
}

struct AnnotationColor: Equatable, Hashable {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat
    var a: CGFloat

    static let red = AnnotationColor(r: 1.0, g: 0.23, b: 0.19, a: 1.0)
    static let orange = AnnotationColor(r: 1.0, g: 0.58, b: 0.0, a: 1.0)
    static let yellow = AnnotationColor(r: 1.0, g: 0.80, b: 0.0, a: 1.0)
    static let green = AnnotationColor(r: 0.20, g: 0.78, b: 0.35, a: 1.0)
    static let blue = AnnotationColor(r: 0.0, g: 0.48, b: 1.0, a: 1.0)
    static let purple = AnnotationColor(r: 0.69, g: 0.32, b: 0.87, a: 1.0)
    static let white = AnnotationColor(r: 1.0, g: 1.0, b: 1.0, a: 1.0)
    static let black = AnnotationColor(r: 0.08, g: 0.08, b: 0.09, a: 1.0)
    static let clear = AnnotationColor(r: 0, g: 0, b: 0, a: 0)

    static let presets: [AnnotationColor] = [
        .red, .orange, .yellow, .green, .blue, .purple, .white, .black
    ]

    var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.systemRed
        self.r = ns.redComponent
        self.g = ns.greenComponent
        self.b = ns.blueComponent
        self.a = ns.alphaComponent
    }

    init(nsColor: NSColor) {
        let ns = nsColor.usingColorSpace(.sRGB) ?? NSColor.systemRed
        self.r = ns.redComponent
        self.g = ns.greenComponent
        self.b = ns.blueComponent
        self.a = ns.alphaComponent
    }

    func withAlpha(_ alpha: CGFloat) -> AnnotationColor {
        AnnotationColor(r: r, g: g, b: b, a: alpha)
    }

    func matchesRGB(_ other: AnnotationColor) -> Bool {
        abs(r - other.r) < 0.02 && abs(g - other.g) < 0.02 && abs(b - other.b) < 0.02
    }

    /// Relative luminance (0 = black, 1 = white) for auto-contrast text/borders.
    var luminance: CGFloat {
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    var contrastNSColor: NSColor {
        luminance > 0.62 ? NSColor(srgbRed: 0.08, green: 0.08, blue: 0.10, alpha: 1.0) : NSColor.white
    }

    var contrastCGColor: CGColor {
        luminance > 0.62
            ? CGColor(srgbRed: 0.08, green: 0.08, blue: 0.10, alpha: 0.92)
            : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92)
    }
}

enum AnnotationKind: Equatable {
    case arrow
    case rectangle
    case ellipse
    case line
    case freehand
    case highlighter
    case text
    case step
    case blur
    case spotlight

    var displayName: String {
        switch self {
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .line: return "Line"
        case .freehand: return "Pen"
        case .highlighter: return "Highlight"
        case .text: return "Text"
        case .step: return "Step"
        case .blur: return "Blur"
        case .spotlight: return "Spotlight"
        }
    }
}

enum ResizeHandle: CaseIterable, Equatable {
    case topLeft, top, topRight
    case left, right
    case bottomLeft, bottom, bottomRight
    case rotate

    var isCorner: Bool {
        switch self {
        case .topLeft, .topRight, .bottomLeft, .bottomRight: return true
        default: return false
        }
    }
}

struct Annotation: Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: AnnotationKind
    var rect: CGRect
    var rotation: CGFloat = 0
    var startNorm: CGPoint = CGPoint(x: 0, y: 1)
    var endNorm: CGPoint = CGPoint(x: 1, y: 0)
    var normPoints: [CGPoint] = []

    var strokeColor: AnnotationColor = .red
    var fillColor: AnnotationColor = AnnotationColor.red.withAlpha(0.18)
    var hasFill: Bool = false
    var strokeWidth: CGFloat = 4
    var strokeStyle: StrokeStyleKind = .solid
    var arrowHeadStyle: ArrowHeadStyle = .filled
    var cornerRadius: CGFloat = 6

    var text: String = "Text"
    var fontSize: CGFloat = 24
    var fontStyle: AnnotationFontStyle = .system
    var isBold: Bool = true
    var isItalic: Bool = false
    var textAlignment: TextAlignKind = .left

    var opacity: CGFloat = 0.35
    var stepNumber: Int = 1
    var stepStyle: StepStyle = .filled
    var stepFormat: StepFormat = .numbers
    var stepSequence: Int = 1
    var stepCaption: String = ""
    var stepTailPoint: CGPoint? = nil
    var blurMode: BlurMode = .pixelate
    var blurScale: CGFloat = 12
    var isHidden: Bool = false
    var isLocked: Bool = false

    var formattedStepLabel: String {
        stepFormat.format(stepNumber)
    }

    var center: CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }

    func toLocal(_ p: CGPoint) -> CGPoint {
        let c = center
        let dx = p.x - c.x
        let dy = p.y - c.y
        let cosA = cos(-rotation)
        let sinA = sin(-rotation)
        return CGPoint(
            x: c.x + dx * cosA - dy * sinA,
            y: c.y + dx * sinA + dy * cosA
        )
    }

    func toWorld(_ p: CGPoint) -> CGPoint {
        let c = center
        let dx = p.x - c.x
        let dy = p.y - c.y
        let cosA = cos(rotation)
        let sinA = sin(rotation)
        return CGPoint(
            x: c.x + dx * cosA - dy * sinA,
            y: c.y + dx * sinA + dy * cosA
        )
    }

    func localPoint(forNormalized n: CGPoint) -> CGPoint {
        CGPoint(x: rect.minX + n.x * rect.width, y: rect.minY + n.y * rect.height)
    }

    func handlePosition(_ handle: ResizeHandle, rotateOffset: CGFloat) -> CGPoint {
        let local: CGPoint
        switch handle {
        case .topLeft:     local = CGPoint(x: rect.minX, y: rect.minY)
        case .top:         local = CGPoint(x: rect.midX, y: rect.minY)
        case .topRight:    local = CGPoint(x: rect.maxX, y: rect.minY)
        case .left:        local = CGPoint(x: rect.minX, y: rect.midY)
        case .right:       local = CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomLeft:  local = CGPoint(x: rect.minX, y: rect.maxY)
        case .bottom:      local = CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomRight: local = CGPoint(x: rect.maxX, y: rect.maxY)
        case .rotate:      local = CGPoint(x: rect.midX, y: rect.minY - rotateOffset)
        }
        return toWorld(local)
    }

    func hitTestHandle(_ worldPoint: CGPoint, handleRadius: CGFloat, rotateOffset: CGFloat) -> ResizeHandle? {
        for handle in ResizeHandle.allCases {
            let pos = handlePosition(handle, rotateOffset: rotateOffset)
            if hypot(worldPoint.x - pos.x, worldPoint.y - pos.y) <= handleRadius {
                return handle
            }
        }
        return nil
    }

    func hitTestBody(_ worldPoint: CGPoint, tolerance: CGFloat) -> Bool {
        let p = toLocal(worldPoint)
        let pad = max(tolerance, strokeWidth * 0.6 + 4)

        switch kind {
        case .rectangle, .text, .blur, .spotlight:
            if hasFill || kind == .text || kind == .blur || kind == .spotlight {
                return rect.insetBy(dx: -pad, dy: -pad).contains(p)
            }
            let outer = rect.insetBy(dx: -pad, dy: -pad)
            let inner = rect.insetBy(dx: pad, dy: pad)
            return outer.contains(p) && !inner.contains(p)

        case .ellipse, .step:
            let rx = max(rect.width / 2, 1)
            let ry = max(rect.height / 2, 1)
            let nx = (p.x - rect.midX) / rx
            let ny = (p.y - rect.midY) / ry
            let d = hypot(nx, ny)
            if hasFill || kind == .step {
                return d <= 1.0 + pad / min(rx, ry)
            }
            let normPad = pad / max(min(rx, ry), 1)
            return abs(d - 1.0) <= normPad

        case .arrow, .line:
            let a = localPoint(forNormalized: startNorm)
            let b = localPoint(forNormalized: endNorm)
            return Self.distanceToSegment(p, a, b) <= pad

        case .freehand, .highlighter:
            guard normPoints.count >= 2 else {
                return rect.insetBy(dx: -pad, dy: -pad).contains(p)
            }
            let extraPad = kind == .highlighter ? max(pad, strokeWidth * 1.4) : pad
            for i in 0..<(normPoints.count - 1) {
                let a = localPoint(forNormalized: normPoints[i])
                let b = localPoint(forNormalized: normPoints[i + 1])
                if Self.distanceToSegment(p, a, b) <= extraPad {
                    return true
                }
            }
            return false
        }
    }

    static func distanceToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 0.0001 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(p.x - proj.x, p.y - proj.y)
    }
}

@MainActor
final class AnnotationStore: ObservableObject {
    @Published var annotations: [Annotation] = []
    @Published var selectedIDs: Set<UUID> = []
    @Published var activeTool: AnnotationTool = .arrow

    // Style defaults
    @Published var strokeColor: AnnotationColor = .red
    @Published var fillColor: AnnotationColor = AnnotationColor.red.withAlpha(0.18)
    @Published var hasFill: Bool = false
    @Published var strokeWidth: CGFloat = 4
    @Published var strokeStyle: StrokeStyleKind = .solid
    @Published var arrowHeadStyle: ArrowHeadStyle = .filled
    @Published var cornerRadius: CGFloat = 6

    @Published var fontSize: CGFloat = 24
    @Published var fontStyle: AnnotationFontStyle = .system
    @Published var isBold: Bool = true
    @Published var isItalic: Bool = false
    @Published var textAlignment: TextAlignKind = .left

    @Published var highlightOpacity: CGFloat = 0.35
    @Published var penOpacity: CGFloat = 1.0
    @Published var stepSize: CGFloat = 32
    @Published var stepStyle: StepStyle = .filled
    @Published var stepFormat: StepFormat = .numbers
    @Published var stepSequence: Int = 1
    @Published var stepStartAt: Int = 1
    @Published var stepSnapToUI: Bool = false
    @Published var detectedUIRects: [CGRect] = []
    @Published var nextStepCounter: Int = 1
    @Published var blurMode: BlurMode = .pixelate
    @Published var blurScale: CGFloat = 12
    private var stepStartAtBySeq: [Int: Int] = [1: 1]

    @Published var recentColors: [AnnotationColor] = []
    @Published var beautify: BeautifyConfig = BeautifyConfig()
    @Published var exportConfig: ExportConfig = ExportConfig()
    @Published var isDirty: Bool = false

    @Published private(set) var canUndo: Bool = false
    @Published private(set) var canRedo: Bool = false

    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var pendingUndoSnapshot: [Annotation]? = nil
    private let maxUndoDepth = 100

    var selectedID: UUID? {
        get { selectedIDs.first }
        set {
            if let id = newValue {
                selectedIDs = [id]
            } else {
                selectedIDs.removeAll()
            }
        }
    }

    var selectedAnnotation: Annotation? {
        guard let id = selectedID else { return nil }
        return annotations.first(where: { $0.id == id })
    }

    func select(_ id: UUID?, additive: Bool = false) {
        if let id = id {
            if additive {
                if selectedIDs.contains(id) {
                    selectedIDs.remove(id)
                } else {
                    selectedIDs.insert(id)
                }
            } else {
                selectedIDs = [id]
            }
        } else {
            selectedIDs.removeAll()
        }
        if let ann = selectedAnnotation {
            strokeColor = ann.strokeColor
            fillColor = ann.fillColor
            hasFill = ann.hasFill
            strokeWidth = ann.strokeWidth
            strokeStyle = ann.strokeStyle
            arrowHeadStyle = ann.arrowHeadStyle
            cornerRadius = ann.cornerRadius
            fontSize = ann.fontSize
            fontStyle = ann.fontStyle
            isBold = ann.isBold
            isItalic = ann.isItalic
            textAlignment = ann.textAlignment
            if ann.kind == .highlighter { highlightOpacity = ann.opacity }
            else if ann.kind == .freehand { penOpacity = ann.opacity }
            if ann.kind == .step {
                stepStyle = ann.stepStyle
                stepFormat = ann.stepFormat
                stepSequence = ann.stepSequence
            }
            blurMode = ann.blurMode
            blurScale = ann.blurScale
        }
    }

    func recordRecentColor(_ color: AnnotationColor) {
        if AnnotationColor.presets.contains(where: { $0.matchesRGB(color) }) { return }
        recentColors.removeAll(where: { $0.matchesRGB(color) })
        recentColors.insert(color.withAlpha(1.0), at: 0)
        if recentColors.count > 5 { recentColors.removeLast() }
    }

    func resetStepCounter() {
        stepStartAt = 1
        stepStartAtBySeq[stepSequence] = 1
        renumberSteps()
    }

    func setStepSequence(_ seq: Int) {
        stepSequence = max(1, min(9, seq))
        stepStartAt = stepStartAtBySeq[stepSequence] ?? 1
        syncStepCounter()
    }

    func setStepStartAt(_ start: Int) {
        let clamped = max(1, min(999, start))
        stepStartAt = clamped
        stepStartAtBySeq[stepSequence] = clamped
        renumberSteps()
    }

    func syncStepCounter() {
        let start = stepStartAtBySeq[stepSequence] ?? stepStartAt
        let count = annotations.filter { $0.kind == .step && $0.stepSequence == stepSequence }.count
        nextStepCounter = start + count
    }

    func resolvedStepDiameter(for imageSize: CGSize) -> CGFloat {
        let ref = max(imageSize.width, imageSize.height)
        let resScale = max(0.85, min(2.4, ref / 1440.0))
        return (stepSize * resScale).rounded()
    }

    func setStepStyle(_ style: StepStyle) {
        stepStyle = style
        updateSelected(recordUndo: true) {
            if $0.kind == .step { $0.stepStyle = style }
        }
    }

    func setStepFormat(_ format: StepFormat) {
        stepFormat = format
        updateSelected(recordUndo: true) {
            if $0.kind == .step { $0.stepFormat = format }
        }
    }

    func setStepSize(_ size: CGFloat, imageSize: CGSize, recordUndo: Bool = true) {
        stepSize = max(20, min(64, size))
        let d = resolvedStepDiameter(for: imageSize)
        updateSelected(recordUndo: recordUndo) {
            if $0.kind == .step {
                let c = $0.center
                $0.rect = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
            }
        }
    }

    func setStepCaption(_ id: UUID, caption: String) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        if annotations[idx].stepCaption == caption { return }
        pushUndoSnapshot()
        annotations[idx].stepCaption = caption
    }

    func clearSteps() {
        let hasSteps = annotations.contains(where: { $0.kind == .step })
        guard hasSteps else { return }
        pushUndoSnapshot()
        annotations.removeAll(where: { $0.kind == .step })
        selectedIDs = selectedIDs.filter { id in annotations.contains(where: { $0.id == id }) }
        syncStepCounter()
    }

    func reorderStep(fromID: UUID, toID: UUID) {
        guard fromID != toID,
              let fromIdx = annotations.firstIndex(where: { $0.id == fromID }),
              let toIdx = annotations.firstIndex(where: { $0.id == toID }) else { return }
        pushUndoSnapshot()
        let item = annotations.remove(at: fromIdx)
        annotations.insert(item, at: toIdx)
        renumberSteps()
    }

    var allStepAnnotations: [Annotation] {
        annotations.filter { $0.kind == .step }
    }

    func exportStepLegendMarkdown() -> String {
        let steps = allStepAnnotations
        if steps.isEmpty { return "" }
        let seqs = Array(Set(steps.map(\.stepSequence))).sorted()
        var lines: [String] = []
        for seq in seqs {
            if seqs.count > 1 {
                lines.append("### Sequence \(seq)")
            }
            let seqSteps = steps.filter { $0.stepSequence == seq }
            for s in seqSteps {
                let cap = s.stepCaption.trimmingCharacters(in: .whitespacesAndNewlines)
                lines.append("- **\(s.formattedStepLabel).** \(cap.isEmpty ? "Step \(s.formattedStepLabel)" : cap)")
            }
        }
        return lines.joined(separator: "\n")
    }

    func pushUndoSnapshot(_ snapshot: [Annotation]? = nil) {
        let state = snapshot ?? annotations
        if undoStack.last == state { return }
        undoStack.append(state)
        if undoStack.count > maxUndoDepth { undoStack.removeFirst() }
        redoStack.removeAll()
        isDirty = true
        syncUndoFlags()
    }

    func beginInteractiveEdit() {
        if pendingUndoSnapshot == nil {
            pendingUndoSnapshot = annotations
        }
    }

    func commitInteractiveEdit() {
        if let snap = pendingUndoSnapshot {
            if snap != annotations {
                pushUndoSnapshot(snap)
            }
            pendingUndoSnapshot = nil
        }
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = prev
        selectedIDs = selectedIDs.filter { id in annotations.contains(where: { $0.id == id }) }
        syncStepCounter()
        syncUndoFlags()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        selectedIDs = selectedIDs.filter { id in annotations.contains(where: { $0.id == id }) }
        syncStepCounter()
        syncUndoFlags()
    }

    private func syncUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    func updateSelected(recordUndo: Bool = true, _ mutate: (inout Annotation) -> Void) {
        guard !selectedIDs.isEmpty else { return }
        if recordUndo { pushUndoSnapshot() }
        for idx in annotations.indices where selectedIDs.contains(annotations[idx].id) {
            mutate(&annotations[idx])
        }
        isDirty = true
    }

    func setStrokeColor(_ color: AnnotationColor, recordUndo: Bool = true) {
        strokeColor = color
        recordRecentColor(color)
        updateSelected(recordUndo: recordUndo) { $0.strokeColor = color }
    }

    func setFillColor(_ color: AnnotationColor, recordUndo: Bool = true) {
        fillColor = color
        hasFill = true
        recordRecentColor(color)
        updateSelected(recordUndo: recordUndo) {
            $0.fillColor = color
            $0.hasFill = true
        }
    }

    func setHasFill(_ enabled: Bool) {
        hasFill = enabled
        updateSelected(recordUndo: true) { $0.hasFill = enabled }
    }

    func setStrokeWidth(_ width: CGFloat, recordUndo: Bool = true) {
        let clamped = max(1, min(24, width))
        strokeWidth = clamped
        updateSelected(recordUndo: recordUndo) { $0.strokeWidth = clamped }
    }

    func setStrokeStyle(_ style: StrokeStyleKind) {
        strokeStyle = style
        updateSelected(recordUndo: true) { $0.strokeStyle = style }
    }

    func setArrowHeadStyle(_ style: ArrowHeadStyle) {
        arrowHeadStyle = style
        updateSelected(recordUndo: true) { $0.arrowHeadStyle = style }
    }

    func setCornerRadius(_ radius: CGFloat, recordUndo: Bool = true) {
        cornerRadius = max(0, min(48, radius))
        updateSelected(recordUndo: recordUndo) { $0.cornerRadius = cornerRadius }
    }

    func setFontSize(_ size: CGFloat, recordUndo: Bool = true) {
        fontSize = size
        updateSelected(recordUndo: recordUndo) { $0.fontSize = size }
    }

    func setFontStyle(_ style: AnnotationFontStyle) {
        fontStyle = style
        updateSelected(recordUndo: true) { $0.fontStyle = style }
    }

    func setBold(_ bold: Bool) {
        isBold = bold
        updateSelected(recordUndo: true) { $0.isBold = bold }
    }

    func setItalic(_ italic: Bool) {
        isItalic = italic
        updateSelected(recordUndo: true) { $0.isItalic = italic }
    }

    func setTextAlignment(_ align: TextAlignKind) {
        textAlignment = align
        updateSelected(recordUndo: true) { $0.textAlignment = align }
    }

    func setHighlightOpacity(_ opacity: CGFloat, recordUndo: Bool = true) {
        highlightOpacity = opacity
        updateSelected(recordUndo: recordUndo) { $0.opacity = opacity }
    }

    func setPenOpacity(_ opacity: CGFloat, recordUndo: Bool = true) {
        penOpacity = opacity
        updateSelected(recordUndo: recordUndo) { $0.opacity = opacity }
    }

    func setBlurMode(_ mode: BlurMode) {
        blurMode = mode
        updateSelected(recordUndo: true) { $0.blurMode = mode }
    }

    func setBlurScale(_ scale: CGFloat, recordUndo: Bool = true) {
        blurScale = scale
        updateSelected(recordUndo: recordUndo) { $0.blurScale = scale }
    }

    func setRotation(_ radians: CGFloat, recordUndo: Bool = true) {
        updateSelected(recordUndo: recordUndo) { $0.rotation = radians }
    }

    func nudgeSelected(dx: CGFloat, dy: CGFloat) {
        updateSelected(recordUndo: true) {
            $0.rect = $0.rect.offsetBy(dx: dx, dy: dy)
        }
    }

    func bringToFront() {
        guard !selectedIDs.isEmpty else { return }
        pushUndoSnapshot()
        let selected = annotations.filter { selectedIDs.contains($0.id) }
        let rest = annotations.filter { !selectedIDs.contains($0.id) }
        annotations = rest + selected
    }

    func sendToBack() {
        guard !selectedIDs.isEmpty else { return }
        pushUndoSnapshot()
        let selected = annotations.filter { selectedIDs.contains($0.id) }
        let rest = annotations.filter { !selectedIDs.contains($0.id) }
        annotations = selected + rest
    }

    func deleteSelected() {
        guard !selectedIDs.isEmpty else { return }
        pushUndoSnapshot()
        annotations.removeAll(where: { selectedIDs.contains($0.id) })
        selectedIDs.removeAll()
        renumberSteps()
    }

    func renumberSteps() {
        var nextBySeq: [Int: Int] = [:]
        for i in annotations.indices where annotations[i].kind == .step {
            let seq = annotations[i].stepSequence
            let n = nextBySeq[seq] ?? (stepStartAtBySeq[seq] ?? 1)
            annotations[i].stepNumber = n
            nextBySeq[seq] = n + 1
        }
        syncStepCounter()
    }

    func duplicateSelected(offset: CGFloat = 18) -> [UUID] {
        guard !selectedIDs.isEmpty else { return [] }
        pushUndoSnapshot()
        var newIDs: [UUID] = []
        let targets = annotations.filter { selectedIDs.contains($0.id) }
        for var copy in targets {
            copy.id = UUID()
            copy.rect = copy.rect.offsetBy(dx: offset, dy: offset)
            if copy.kind == .step {
                copy.stepNumber = nextStepCounter
                nextStepCounter += 1
            }
            annotations.append(copy)
            newIDs.append(copy.id)
        }
        selectedIDs = Set(newIDs)
        return newIDs
    }

    func clearAll() {
        guard !annotations.isEmpty else { return }
        pushUndoSnapshot()
        annotations.removeAll()
        selectedIDs.removeAll()
        nextStepCounter = 1
    }

    func toggleHidden(_ id: UUID) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        annotations[idx].isHidden.toggle()
        if annotations[idx].isHidden { selectedIDs.remove(id) }
    }

    func toggleLocked(_ id: UUID) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        annotations[idx].isLocked.toggle()
        if annotations[idx].isLocked { selectedIDs.remove(id) }
    }

    func moveLayer(_ id: UUID, delta: Int) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        let target = idx + delta
        guard target >= 0 && target < annotations.count else { return }
        pushUndoSnapshot()
        let item = annotations.remove(at: idx)
        annotations.insert(item, at: target)
    }

    func hitTestAnnotation(at imagePoint: CGPoint, tolerance: CGFloat) -> UUID? {
        for ann in annotations.reversed() {
            if ann.isHidden || ann.isLocked { continue }
            if ann.hitTestBody(imagePoint, tolerance: tolerance) {
                return ann.id
            }
        }
        return nil
    }
}
