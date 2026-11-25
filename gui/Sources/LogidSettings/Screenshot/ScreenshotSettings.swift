import AppKit
import CoreGraphics
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum ScreenshotAutoAction: String, CaseIterable, Identifiable {
    case copy
    case save
    case editor
    case pin

    var id: String { rawValue }
    var label: String {
        switch self {
        case .copy: return "Copy"
        case .save: return "Save"
        case .editor: return "Open Editor"
        case .pin: return "Pin Floating"
        }
    }
}

struct CaptureHistoryItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var filePath: String
    var date: Date = Date()
    var appName: String = ""
    var ocrText: String = ""
    var isFavorite: Bool = false
    var tags: [String] = []

    var fileURL: URL { URL(fileURLWithPath: filePath) }
}

@MainActor
final class ScreenshotPreferences: ObservableObject {
    static let shared = ScreenshotPreferences()

    @AppStorage("ss.saveFolder") var saveFolderPath: String = (
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first?.path
            ?? NSHomeDirectory()
    )
    @AppStorage("ss.format") var formatRaw: String = ExportFormat.png.rawValue
    @AppStorage("ss.scale") var exportScale: Int = 2
    @AppStorage("ss.stripMetadata") var stripMetadata: Bool = true
    @AppStorage("ss.filenameTemplate") var filenameTemplate: String = "Screenshot-{date}-{time}-{app}"
    @AppStorage("ss.autoAction") var autoActionRaw: String = ScreenshotAutoAction.copy.rawValue
    @AppStorage("ss.quickMode") var quickMode: Bool = false
    @AppStorage("ss.shutterSound") var shutterSound: Bool = false
    @AppStorage("ss.hapticSnap") var hapticSnap: Bool = true
    @AppStorage("ss.warnSecrets") var warnOnSecrets: Bool = true
    @AppStorage("ss.firstRunOverlay") var showFirstRunOverlay: Bool = true
    @AppStorage("ss.cleanupDays") var autoCleanupDays: Int = 14

    var saveFolderURL: URL {
        get { URL(fileURLWithPath: saveFolderPath) }
        set { saveFolderPath = newValue.path }
    }

    var format: ExportFormat {
        get { ExportFormat(rawValue: formatRaw) ?? .png }
        set { formatRaw = newValue.rawValue }
    }

    var autoAction: ScreenshotAutoAction {
        get { ScreenshotAutoAction(rawValue: autoActionRaw) ?? .copy }
        set { autoActionRaw = newValue.rawValue }
    }

    func resolveFilename(appName: String? = nil) -> String {
        let now = Date()
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let tf = DateFormatter(); tf.dateFormat = "HHmmss"
        let frontApp = (appName ?? NSWorkspace.shared.frontmostApplication?.localizedName ?? "Screen")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: " ", with: "_")
        var name = filenameTemplate.isEmpty ? "Screenshot-{date}-{time}" : filenameTemplate
        name = name.replacingOccurrences(of: "{date}", with: df.string(from: now))
        name = name.replacingOccurrences(of: "{time}", with: tf.string(from: now))
        name = name.replacingOccurrences(of: "{app}", with: frontApp)
        return "\(name).\(format.rawValue)"
    }

    static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecordingPermission() {
        _ = CGRequestScreenCaptureAccess()
    }
}

@MainActor
final class CaptureHistoryStore: ObservableObject {
    static let shared = CaptureHistoryStore()
    @Published var items: [CaptureHistoryItem] = []

    private let storeURL: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("LogidSettings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storeURL = dir.appendingPathComponent("screenshot_history.json")
        load()
        cleanupOld()
    }

    func record(url: URL, appName: String, ocrText: String) {
        let item = CaptureHistoryItem(filePath: url.path, date: Date(), appName: appName, ocrText: ocrText)
        items.insert(item, at: 0)
        if items.count > 100 { items.removeLast() }
        save()
    }

    func toggleFavorite(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isFavorite.toggle()
        save()
    }

    func delete(_ id: UUID) {
        items.removeAll(where: { $0.id == id })
        save()
    }

    func filtered(query: String, favoritesOnly: Bool) -> [CaptureHistoryItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if favoritesOnly && !item.isFavorite { return false }
            if q.isEmpty { return true }
            return item.ocrText.lowercased().contains(q)
                || item.appName.lowercased().contains(q)
                || item.tags.contains(where: { $0.lowercased().contains(q) })
                || item.fileURL.lastPathComponent.lowercased().contains(q)
        }
    }

    private func cleanupOld() {
        let days = ScreenshotPreferences.shared.autoCleanupDays
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        items.removeAll { !$0.isFavorite && $0.date < cutoff }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([CaptureHistoryItem].self, from: data) else { return }
        items = decoded.filter { FileManager.default.fileExists(atPath: $0.filePath) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }
}

enum ShortGIFRecorder {
    /// Captures a short animated GIF (3s @ 8fps) from a screen rect and writes to `url`.
    static func recordGIF(displayID: CGDirectDisplayID, screenSize: CGSize, selection: CGRect, duration: Double = 3.0, fps: Int = 8, to url: URL, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let totalFrames = max(4, Int(duration * Double(fps)))
            let interval = 1.0 / Double(fps)
            var frames: [CGImage] = []

            for _ in 0..<totalFrames {
                if let full = CGDisplayCreateImage(displayID) {
                    let sx = CGFloat(full.width) / max(screenSize.width, 1)
                    let sy = CGFloat(full.height) / max(screenSize.height, 1)
                    let pxRect = CGRect(
                        x: selection.minX * sx, y: selection.minY * sy,
                        width: selection.width * sx, height: selection.height * sy
                    ).intersection(CGRect(x: 0, y: 0, width: full.width, height: full.height))
                    if let crop = full.cropping(to: pxRect) {
                        frames.append(crop)
                    }
                }
                Thread.sleep(forTimeInterval: interval)
            }

            guard !frames.isEmpty,
                  let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
                DispatchQueue.main.async { completion(false) }
                return
            }

            let fileProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
            let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: interval]] as CFDictionary
            CGImageDestinationSetProperties(dest, fileProps)
            for f in frames {
                CGImageDestinationAddImage(dest, f, frameProps)
            }
            let ok = CGImageDestinationFinalize(dest)
            DispatchQueue.main.async { completion(ok) }
        }
    }
}

enum ScrollingCaptureHelper {
    /// Captures 3 auto-scrolled frames and stitches them vertically into a single `NSImage`.
    static func captureStitched(displayID: CGDirectDisplayID, screenSize: CGSize, selection: CGRect, steps: Int = 3, completion: @escaping (NSImage?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var slices: [CGImage] = []
            for i in 0..<steps {
                if let full = CGDisplayCreateImage(displayID) {
                    let sx = CGFloat(full.width) / max(screenSize.width, 1)
                    let sy = CGFloat(full.height) / max(screenSize.height, 1)
                    let pxRect = CGRect(
                        x: selection.minX * sx, y: selection.minY * sy,
                        width: selection.width * sx, height: selection.height * sy
                    ).intersection(CGRect(x: 0, y: 0, width: full.width, height: full.height))
                    if let crop = full.cropping(to: pxRect) {
                        slices.append(crop)
                    }
                }
                if i < steps - 1 {
                    if let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -Int32(selection.height * 0.7), wheel2: 0, wheel3: 0) {
                        scroll.post(tap: .cghidEventTap)
                    }
                    Thread.sleep(forTimeInterval: 0.25)
                }
            }

            guard let first = slices.first else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let w = first.width
            let totalH = slices.reduce(0) { $0 + $1.height }
            let cs = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(data: nil, width: w, height: totalH, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            var y = totalH
            for s in slices {
                y -= s.height
                ctx.draw(s, in: CGRect(x: 0, y: y, width: s.width, height: s.height))
            }
            let out = ctx.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: selection.width, height: selection.height * CGFloat(slices.count))) }
            DispatchQueue.main.async { completion(out) }
        }
    }
}
