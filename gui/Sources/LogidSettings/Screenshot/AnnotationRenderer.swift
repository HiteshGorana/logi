import AppKit
import CoreGraphics
import CoreImage
import Foundation
import Vision

enum AnnotationRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Draw a single annotation into a top-left-origin `CGContext` in image logical coordinates.
    static func draw(_ ann: Annotation, in ctx: CGContext, baseImage: NSImage? = nil) {
        ctx.saveGState()

        let c = ann.center
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: ann.rotation)
        ctx.translateBy(x: -c.x, y: -c.y)

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(ann.strokeWidth)
        let dash = ann.strokeStyle.dashPattern(for: ann.strokeWidth)
        if !dash.isEmpty {
            ctx.setLineDash(phase: 0, lengths: dash)
        }

        switch ann.kind {
        case .rectangle:
            let cr = min(ann.cornerRadius, min(ann.rect.width, ann.rect.height) * 0.5)
            let path = CGPath(roundedRect: ann.rect, cornerWidth: cr, cornerHeight: cr, transform: nil)
            if ann.hasFill {
                ctx.setFillColor(ann.fillColor.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
            }
            ctx.setStrokeColor(ann.strokeColor.cgColor)
            ctx.addPath(path)
            ctx.strokePath()

        case .ellipse:
            if ann.hasFill {
                ctx.setFillColor(ann.fillColor.cgColor)
                ctx.fillEllipse(in: ann.rect)
            }
            ctx.setStrokeColor(ann.strokeColor.cgColor)
            ctx.strokeEllipse(in: ann.rect)

        case .line:
            let a = ann.localPoint(forNormalized: ann.startNorm)
            let b = ann.localPoint(forNormalized: ann.endNorm)
            ctx.setStrokeColor(ann.strokeColor.cgColor)
            ctx.beginPath()
            ctx.move(to: a)
            ctx.addLine(to: b)
            ctx.strokePath()

        case .arrow:
            let a = ann.localPoint(forNormalized: ann.startNorm)
            let b = ann.localPoint(forNormalized: ann.endNorm)
            let headLen = max(14, ann.strokeWidth * 4.2)
            let headAngle: CGFloat = .pi / 6.5

            if ann.arrowHeadStyle == .curved {
                let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                let dx = b.x - a.x, dy = b.y - a.y
                let ctrl = CGPoint(x: mid.x - dy * 0.22, y: mid.y + dx * 0.22)
                let endAngle = atan2(b.y - ctrl.y, b.x - ctrl.x)
                ctx.setStrokeColor(ann.strokeColor.cgColor)
                ctx.beginPath()
                ctx.move(to: a)
                ctx.addQuadCurve(to: b, control: ctrl)
                ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
                drawArrowHead(tip: b, angle: endAngle, headLen: headLen, headAngle: headAngle, style: .filled, color: ann.strokeColor.cgColor, in: ctx)
                break
            }

            let angle = atan2(b.y - a.y, b.x - a.x)
            let shaftStart = ann.arrowHeadStyle == .doubleHead
                ? CGPoint(x: a.x + cos(angle) * (headLen * 0.55), y: a.y + sin(angle) * (headLen * 0.55))
                : a
            let shaftEnd = ann.arrowHeadStyle == .open
                ? b
                : CGPoint(x: b.x - cos(angle) * (headLen * 0.55), y: b.y - sin(angle) * (headLen * 0.55))

            ctx.setStrokeColor(ann.strokeColor.cgColor)
            ctx.beginPath()
            ctx.move(to: shaftStart)
            ctx.addLine(to: shaftEnd)
            ctx.strokePath()

            ctx.setLineDash(phase: 0, lengths: [])
            drawArrowHead(tip: b, angle: angle, headLen: headLen, headAngle: headAngle, style: ann.arrowHeadStyle, color: ann.strokeColor.cgColor, in: ctx)
            if ann.arrowHeadStyle == .doubleHead {
                drawArrowHead(tip: a, angle: angle + .pi, headLen: headLen, headAngle: headAngle, style: .filled, color: ann.strokeColor.cgColor, in: ctx)
            }

        case .freehand, .highlighter:
            guard ann.normPoints.count >= 2 else { break }
            let isHL = ann.kind == .highlighter
            if isHL {
                ctx.setLineWidth(max(ann.strokeWidth * 3.2, 16))
                ctx.setStrokeColor(ann.strokeColor.withAlpha(ann.opacity).cgColor)
                ctx.setLineDash(phase: 0, lengths: [])
            } else {
                ctx.setStrokeColor(ann.strokeColor.withAlpha(ann.opacity).cgColor)
            }
            let pts = ann.normPoints.map { ann.localPoint(forNormalized: $0) }
            ctx.beginPath()
            ctx.move(to: pts[0])
            if pts.count == 2 {
                ctx.addLine(to: pts[1])
            } else {
                for i in 1..<(pts.count - 1) {
                    let mid = CGPoint(
                        x: (pts[i].x + pts[i + 1].x) * 0.5,
                        y: (pts[i].y + pts[i + 1].y) * 0.5
                    )
                    ctx.addQuadCurve(to: mid, control: pts[i])
                }
                ctx.addLine(to: pts[pts.count - 1])
            }
            ctx.strokePath()

        case .text:
            if ann.hasFill {
                let bgPath = CGPath(roundedRect: ann.rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
                ctx.setFillColor(ann.fillColor.cgColor)
                ctx.addPath(bgPath)
                ctx.fillPath()
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = ann.textAlignment.nsAlignment
            let font = ann.fontStyle.nsFont(size: ann.fontSize, bold: ann.isBold, italic: ann.isItalic)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor(cgColor: ann.strokeColor.cgColor) ?? NSColor.systemRed,
                .paragraphStyle: paragraph
            ]
            let insetRect = ann.rect.insetBy(dx: 6, dy: 4)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            (ann.text as NSString).draw(in: insetRect, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case .step:
            let side = min(ann.rect.width, ann.rect.height)
            let center = CGPoint(x: ann.rect.midX, y: ann.rect.midY)
            let label = ann.formattedStepLabel
            let fontSize = max(12, side * (label.count > 2 ? 0.38 : 0.50))
            let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
            let fgNSColor = ann.stepStyle == .ring
                ? (NSColor(cgColor: ann.strokeColor.cgColor) ?? NSColor.systemRed)
                : ann.strokeColor.contrastNSColor
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: fgNSColor
            ]
            let sz = (label as NSString).size(withAttributes: attrs)

            let badgeRect: CGRect
            if ann.stepStyle == .pill {
                let w = max(side * 1.35, sz.width + side * 0.65)
                badgeRect = CGRect(x: center.x - w / 2, y: center.y - side / 2, width: w, height: side)
            } else {
                badgeRect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
            }

            // Optional tail pointer (drawn beneath badge)
            if let tailWorld = ann.stepTailPoint {
                let tail = ann.toLocal(tailWorld)
                let dx = tail.x - center.x
                let dy = tail.y - center.y
                let dist = hypot(dx, dy)
                if dist > side * 0.55 {
                    let angle = atan2(dy, dx)
                    let perpX = -sin(angle)
                    let perpY = cos(angle)
                    let baseW = max(4, side * 0.22)
                    let p1 = CGPoint(x: center.x + perpX * baseW, y: center.y + perpY * baseW)
                    let p2 = CGPoint(x: center.x - perpX * baseW, y: center.y - perpY * baseW)
                    ctx.saveGState()
                    ctx.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 4, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
                    ctx.setFillColor(ann.strokeColor.cgColor)
                    ctx.beginPath()
                    ctx.move(to: p1)
                    ctx.addLine(to: tail)
                    ctx.addLine(to: p2)
                    ctx.closePath()
                    ctx.fillPath()
                    ctx.restoreGState()
                }
            }

            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34))
            ctx.setLineDash(phase: 0, lengths: [])

            switch ann.stepStyle {
            case .filled:
                ctx.setFillColor(ann.strokeColor.cgColor)
                ctx.fillEllipse(in: badgeRect)
                ctx.restoreGState()
                ctx.setLineWidth(1.75)
                ctx.setStrokeColor(ann.strokeColor.contrastCGColor)
                ctx.strokeEllipse(in: badgeRect.insetBy(dx: 0.9, dy: 0.9))

            case .ring:
                ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92))
                ctx.fillEllipse(in: badgeRect)
                ctx.restoreGState()
                let ringW = max(2.5, side * 0.11)
                ctx.setLineWidth(ringW)
                ctx.setStrokeColor(ann.strokeColor.cgColor)
                ctx.strokeEllipse(in: badgeRect.insetBy(dx: ringW / 2, dy: ringW / 2))

            case .square:
                let cr = side * 0.24
                let path = CGPath(roundedRect: badgeRect, cornerWidth: cr, cornerHeight: cr, transform: nil)
                ctx.setFillColor(ann.strokeColor.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
                ctx.restoreGState()
                ctx.setLineWidth(1.75)
                ctx.setStrokeColor(ann.strokeColor.contrastCGColor)
                let inner = CGPath(roundedRect: badgeRect.insetBy(dx: 0.9, dy: 0.9), cornerWidth: max(2, cr - 1), cornerHeight: max(2, cr - 1), transform: nil)
                ctx.addPath(inner)
                ctx.strokePath()

            case .pill:
                let cr = side * 0.5
                let path = CGPath(roundedRect: badgeRect, cornerWidth: cr, cornerHeight: cr, transform: nil)
                ctx.setFillColor(ann.strokeColor.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
                ctx.restoreGState()
                ctx.setLineWidth(1.75)
                ctx.setStrokeColor(ann.strokeColor.contrastCGColor)
                let inner = CGPath(roundedRect: badgeRect.insetBy(dx: 0.9, dy: 0.9), cornerWidth: max(2, cr - 1), cornerHeight: max(2, cr - 1), transform: nil)
                ctx.addPath(inner)
                ctx.strokePath()
            }

            let textRect = CGRect(
                x: badgeRect.midX - sz.width / 2,
                y: badgeRect.midY - sz.height / 2,
                width: sz.width,
                height: sz.height
            )
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            (label as NSString).draw(in: textRect, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case .blur:
            if ann.blurMode == .solid {
                let path = CGPath(roundedRect: ann.rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
                ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 1.0))
                ctx.addPath(path)
                ctx.fillPath()
                break
            }
            if let base = baseImage,
               let cgBase = base.cgImage(forProposedRect: nil, context: nil, hints: nil),
               base.size.width > 0, base.size.height > 0 {
                let scaleX = CGFloat(cgBase.width) / base.size.width
                let scaleY = CGFloat(cgBase.height) / base.size.height
                let cropPx = CGRect(
                    x: max(0, ann.rect.minX * scaleX),
                    y: max(0, ann.rect.minY * scaleY),
                    width: max(1, ann.rect.width * scaleX),
                    height: max(1, ann.rect.height * scaleY)
                ).intersection(CGRect(x: 0, y: 0, width: cgBase.width, height: cgBase.height))

                if !cropPx.isEmpty, let cropped = cgBase.cropping(to: cropPx) {
                    let ciImg = CIImage(cgImage: cropped)
                    let filterName = ann.blurMode == .blur ? "CIGaussianBlur" : "CIPixellate"
                    let filter = CIFilter(name: filterName)
                    filter?.setValue(ciImg.clampedToExtent(), forKey: kCIInputImageKey)
                    if ann.blurMode == .blur {
                        filter?.setValue(max(2, ann.blurScale * 0.8 * scaleX), forKey: kCIInputRadiusKey)
                    } else {
                        filter?.setValue(max(4, ann.blurScale * scaleX), forKey: kCIInputScaleKey)
                    }
                    if let out = filter?.outputImage?.cropped(to: ciImg.extent),
                       let pixCG = ciContext.createCGImage(out, from: ciImg.extent) {
                        ctx.saveGState()
                        ctx.translateBy(x: ann.rect.minX, y: ann.rect.maxY)
                        ctx.scaleBy(x: 1, y: -1)
                        ctx.draw(pixCG, in: CGRect(origin: .zero, size: ann.rect.size))
                        ctx.restoreGState()
                        break
                    }
                }
            }
            ctx.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.55, alpha: 0.72))
            ctx.fill(ann.rect)

        case .spotlight:
            // Draw dim overlay outside spotlight rect using even-odd fill
            let canvasBounds = baseImage.map { CGRect(origin: .zero, size: $0.size) } ?? CGRect(x: -4000, y: -4000, width: 8000, height: 8000)
            ctx.saveGState()
            let outer = CGMutablePath()
            outer.addRect(canvasBounds)
            let hole = CGPath(roundedRect: ann.rect, cornerWidth: 8, cornerHeight: 8, transform: nil)
            outer.addPath(hole)
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.52))
            ctx.addPath(outer)
            ctx.fillPath(using: .evenOdd)
            ctx.setLineDash(phase: 0, lengths: [])
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85))
            ctx.setLineWidth(1.5)
            ctx.addPath(hole)
            ctx.strokePath()
            ctx.restoreGState()
        }

        ctx.restoreGState()
    }

    private static func drawArrowHead(
        tip: CGPoint, angle: CGFloat, headLen: CGFloat, headAngle: CGFloat,
        style: ArrowHeadStyle, color: CGColor, in ctx: CGContext
    ) {
        let p1 = CGPoint(x: tip.x - headLen * cos(angle - headAngle), y: tip.y - headLen * sin(angle - headAngle))
        let p2 = CGPoint(x: tip.x - headLen * cos(angle + headAngle), y: tip.y - headLen * sin(angle + headAngle))
        if style == .open {
            ctx.setStrokeColor(color)
            ctx.beginPath()
            ctx.move(to: p1)
            ctx.addLine(to: tip)
            ctx.addLine(to: p2)
            ctx.strokePath()
        } else {
            ctx.setFillColor(color)
            ctx.beginPath()
            ctx.move(to: tip)
            ctx.addLine(to: p1)
            ctx.addLine(to: p2)
            ctx.closePath()
            ctx.fillPath()
        }
    }

    static func cropImage(_ image: NSImage, to logicalRect: CGRect) -> NSImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              image.size.width > 0, image.size.height > 0 else { return nil }
        let scaleX = CGFloat(cg.width) / image.size.width
        let scaleY = CGFloat(cg.height) / image.size.height
        let pxRect = CGRect(
            x: max(0, (logicalRect.minX * scaleX).rounded()),
            y: max(0, (logicalRect.minY * scaleY).rounded()),
            width: max(1, (logicalRect.width * scaleX).rounded()),
            height: max(1, (logicalRect.height * scaleY).rounded())
        ).intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard !pxRect.isEmpty, let cropped = cg.cropping(to: pxRect) else { return nil }
        return NSImage(cgImage: cropped, size: NSSize(width: pxRect.width / scaleX, height: pxRect.height / scaleY))
    }

    /// Composite base screenshot + annotations + optional Beautify framing.
    static func renderComposite(
        baseImage: NSImage,
        annotations: [Annotation],
        beautify: BeautifyConfig = BeautifyConfig(),
        exportScale: Int = 2
    ) -> NSImage? {
        guard let cgBase = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let nativeScale = baseImage.size.width > 0 ? CGFloat(cgBase.width) / baseImage.size.width : 1
        let targetScale = exportScale == 1 ? 1.0 : nativeScale
        let imgW = Int((baseImage.size.width * targetScale).rounded())
        let imgH = Int((baseImage.size.height * targetScale).rounded())
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let innerCtx = CGContext(
            data: nil, width: imgW, height: imgH, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        innerCtx.draw(cgBase, in: CGRect(x: 0, y: 0, width: imgW, height: imgH))
        innerCtx.translateBy(x: 0, y: CGFloat(imgH))
        innerCtx.scaleBy(x: targetScale, y: -targetScale)
        for ann in annotations {
            draw(ann, in: innerCtx, baseImage: baseImage)
        }
        guard let annotatedCG = innerCtx.makeImage() else { return nil }

        if !beautify.isEnabled {
            return NSImage(cgImage: annotatedCG, size: baseImage.size)
        }

        // Beautify framing
        let pad = beautify.padding * targetScale
        let titleH: CGFloat = beautify.showWindowFrame ? (28 * targetScale) : 0
        let totalW = Int((CGFloat(imgW) + pad * 2).rounded())
        let totalH = Int((CGFloat(imgH) + pad * 2 + titleH).rounded())

        guard let outCtx = CGContext(
            data: nil, width: totalW, height: totalH, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Background
        let fullRect = CGRect(x: 0, y: 0, width: totalW, height: totalH)
        switch beautify.background {
        case .none:
            break
        case .solid:
            outCtx.setFillColor(beautify.solidColor.cgColor)
            outCtx.fill(fullRect)
        case .sunset, .ocean, .midnight, .mint:
            let colors: [CGColor]
            switch beautify.background {
            case .sunset:
                colors = [CGColor(srgbRed: 1.0, green: 0.42, blue: 0.36, alpha: 1), CGColor(srgbRed: 0.65, green: 0.24, blue: 0.72, alpha: 1)]
            case .ocean:
                colors = [CGColor(srgbRed: 0.10, green: 0.56, blue: 0.96, alpha: 1), CGColor(srgbRed: 0.14, green: 0.24, blue: 0.68, alpha: 1)]
            case .midnight:
                colors = [CGColor(srgbRed: 0.11, green: 0.13, blue: 0.20, alpha: 1), CGColor(srgbRed: 0.05, green: 0.06, blue: 0.10, alpha: 1)]
            default:
                colors = [CGColor(srgbRed: 0.16, green: 0.78, blue: 0.64, alpha: 1), CGColor(srgbRed: 0.10, green: 0.46, blue: 0.76, alpha: 1)]
            }
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: [0, 1]) {
                outCtx.drawLinearGradient(grad, start: CGPoint(x: 0, y: totalH), end: CGPoint(x: totalW, y: 0), options: [])
            }
        }

        let cardRect = CGRect(x: pad, y: pad, width: CGFloat(imgW), height: CGFloat(imgH) + titleH)
        let cr = beautify.cornerRadius * targetScale
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cr, cornerHeight: cr, transform: nil)

        // Shadow
        outCtx.saveGState()
        outCtx.setShadow(offset: CGSize(width: 0, height: -8 * targetScale), blur: beautify.shadowRadius * targetScale, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42))
        outCtx.setFillColor(CGColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1))
        outCtx.addPath(cardPath)
        outCtx.fillPath()
        outCtx.restoreGState()

        // Clip to rounded card
        outCtx.saveGState()
        outCtx.addPath(cardPath)
        outCtx.clip()

        if beautify.showWindowFrame {
            let barRect = CGRect(x: cardRect.minX, y: cardRect.maxY - titleH, width: cardRect.width, height: titleH)
            outCtx.setFillColor(CGColor(srgbRed: 0.18, green: 0.18, blue: 0.20, alpha: 1))
            outCtx.fill(barRect)
            let dotR = 5.5 * targetScale
            let dotY = barRect.midY
            let dotColors: [CGColor] = [
                CGColor(srgbRed: 1.0, green: 0.37, blue: 0.34, alpha: 1),
                CGColor(srgbRed: 1.0, green: 0.74, blue: 0.18, alpha: 1),
                CGColor(srgbRed: 0.15, green: 0.79, blue: 0.25, alpha: 1)
            ]
            for (i, dc) in dotColors.enumerated() {
                let cx = barRect.minX + (16 + CGFloat(i) * 18) * targetScale
                outCtx.setFillColor(dc)
                outCtx.fillEllipse(in: CGRect(x: cx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2))
            }
        }

        outCtx.draw(annotatedCG, in: CGRect(x: pad, y: pad, width: CGFloat(imgW), height: CGFloat(imgH)))
        outCtx.restoreGState()

        guard let outCG = outCtx.makeImage() else { return nil }
        return NSImage(cgImage: outCG, size: NSSize(width: CGFloat(totalW) / targetScale, height: CGFloat(totalH) / targetScale))
    }

    static func encodeData(
        baseImage: NSImage,
        annotations: [Annotation],
        beautify: BeautifyConfig = BeautifyConfig(),
        format: ExportFormat = .png,
        scale: Int = 2
    ) -> Data? {
        guard let composite = renderComposite(baseImage: baseImage, annotations: annotations, beautify: beautify, exportScale: scale),
              let tiff = composite.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        switch format {
        case .png:
            return rep.representation(using: .png, properties: [:])
        case .jpg:
            return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.90])
        case .webp:
            return rep.representation(using: .png, properties: [:])
        }
    }

    static func copyToClipboard(
        baseImage: NSImage,
        annotations: [Annotation],
        beautify: BeautifyConfig = BeautifyConfig(),
        scale: Int = 2
    ) -> Bool {
        guard let composite = renderComposite(baseImage: baseImage, annotations: annotations, beautify: beautify, exportScale: scale),
              let tiff = composite.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return false
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        pb.setData(tiff, forType: .tiff)
        return true
    }

    static func saveImage(
        baseImage: NSImage,
        annotations: [Annotation],
        beautify: BeautifyConfig = BeautifyConfig(),
        format: ExportFormat = .png,
        scale: Int = 2,
        to url: URL
    ) -> Bool {
        guard let data = encodeData(baseImage: baseImage, annotations: annotations, beautify: beautify, format: format, scale: scale) else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func detectSensitiveRegions(in image: NSImage) -> [CGRect] {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([request])

        let patterns = [
            #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
            #"(?:/Users/|/home/|/var/|~/)[A-Za-z0-9._/\-]+"#,
            #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#,
            #"\b(?:sk-[A-Za-z0-9]{16,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|eyJ[A-Za-z0-9_\-]{12,})\b"#
        ]
        let regexes = patterns.compactMap { try? NSRegularExpression(pattern: $0) }
        var rects: [CGRect] = []
        let w = image.size.width
        let h = image.size.height

        for obs in request.results ?? [] {
            guard let top = obs.topCandidates(1).first else { continue }
            let str = top.string
            let nsStr = str as NSString
            let fullRange = NSRange(location: 0, length: nsStr.length)
            for rx in regexes {
                for match in rx.matches(in: str, range: fullRange) {
                    if let swiftRange = Range(match.range, in: str),
                       let box = try? top.boundingBox(for: swiftRange)?.boundingBox {
                        let r = CGRect(
                            x: box.minX * w - 4,
                            y: (1.0 - box.maxY) * h - 3,
                            width: box.width * w + 8,
                            height: box.height * h + 6
                        )
                        rects.append(r)
                    }
                }
            }
        }
        return rects
    }

    static func detectUIElements(in image: NSImage, completion: @escaping ([CGRect]) -> Void) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            completion([])
            return
        }
        let imgSize = image.size
        DispatchQueue.global(qos: .userInitiated).async {
            var rects: [CGRect] = []
            let rectReq = VNDetectRectanglesRequest()
            rectReq.maximumObservations = 40
            rectReq.minimumConfidence = 0.5
            rectReq.minimumSize = 0.02

            let textReq = VNRecognizeTextRequest()
            textReq.recognitionLevel = .fast
            textReq.usesLanguageCorrection = false

            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            try? handler.perform([rectReq, textReq])

            for obs in rectReq.results ?? [] {
                let b = obs.boundingBox
                rects.append(CGRect(
                    x: b.minX * imgSize.width,
                    y: (1.0 - b.maxY) * imgSize.height,
                    width: b.width * imgSize.width,
                    height: b.height * imgSize.height
                ))
            }
            for obs in textReq.results ?? [] {
                let b = obs.boundingBox
                rects.append(CGRect(
                    x: b.minX * imgSize.width,
                    y: (1.0 - b.maxY) * imgSize.height,
                    width: b.width * imgSize.width,
                    height: b.height * imgSize.height
                ))
            }
            DispatchQueue.main.async {
                completion(rects)
            }
        }
    }
}
