import SwiftUI

struct TilingTabView: View {
    @ObservedObject var store: ConfigStore
    @State private var hoveredZone: SnapZone? = nil

    private enum TileGlyphKind {
        case full, left, right, top, bottom
        case topLeft, topRight, bottomLeft, bottomRight
        case firstThird, center, display, undo
    }

    private struct SnapZone: Equatable {
        let id: String
        let title: String
        let sizeText: String
        let keys: [String]
        let glyph: TileGlyphKind
    }

    private let zoneTopLeft     = SnapZone(id: "tl",  title: "Top-Left Quarter",     sizeText: "50% × 50%",   keys: ["⌃", "⌥", "U"], glyph: .topLeft)
    private let zoneMaximize    = SnapZone(id: "max", title: "Maximize",             sizeText: "100% × 100%", keys: ["⌃", "⌥", "↩"], glyph: .full)
    private let zoneTopRight    = SnapZone(id: "tr",  title: "Top-Right Quarter",    sizeText: "50% × 50%",   keys: ["⌃", "⌥", "I"], glyph: .topRight)
    private let zoneLeft        = SnapZone(id: "l",   title: "Left Half",            sizeText: "50% × 100%",  keys: ["⌃", "⌥", "←"], glyph: .left)
    private let zoneRight       = SnapZone(id: "r",   title: "Right Half",           sizeText: "50% × 100%",  keys: ["⌃", "⌥", "→"], glyph: .right)
    private let zoneBottomLeft  = SnapZone(id: "bl",  title: "Bottom-Left Quarter",  sizeText: "50% × 50%",   keys: ["⌃", "⌥", "J"], glyph: .bottomLeft)
    private let zoneBottom      = SnapZone(id: "bot", title: "Bottom Half",          sizeText: "100% × 50%",  keys: ["⌃", "⌥", "↓"], glyph: .bottom)
    private let zoneBottomRight = SnapZone(id: "br",  title: "Bottom-Right Quarter", sizeText: "50% × 50%",   keys: ["⌃", "⌥", "K"], glyph: .bottomRight)

    private var gapBinding: Binding<Double> {
        Binding(
            get: { Double(min(max(store.config.tilingGap, 0), 40)) },
            set: { store.config.tilingGap = Int(($0 / 2.0).rounded()) * 2 }
        )
    }

    private var gapTextBinding: Binding<String> {
        Binding(
            get: { "\(store.config.tilingGap)" },
            set: { str in
                if let val = Int(str.filter(\.isNumber)) {
                    store.config.tilingGap = min(max(val, 0), 40)
                } else if str.isEmpty {
                    store.config.tilingGap = 0
                }
            }
        )
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Form {
                Section {
                    Toggle(isOn: $store.config.tilingEnabled) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Enable Window Tiling Shortcuts")
                            Text("Snap and resize windows using global keyboard shortcuts (default: on)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: $store.config.tilingSnapAreas) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Enable Drag-to-Edge Snap Areas")
                            Text("Drag any window to a screen edge or corner to snap it (default: on)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Window gap")
                            Text("Space between tiled windows and screen edges")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Slider(value: gapBinding, in: 0...40)
                            .frame(width: 146)
                        HStack(spacing: 4) {
                            TextField("", text: gapTextBinding)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .multilineTextAlignment(.trailing)
                                .font(.callout.monospacedDigit())
                                .frame(width: 38)
                            Text("px")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    sectionHeader("Window Tiling & Snap Areas")
                }

                Section {
                    HStack(alignment: .center, spacing: 16) {
                        snapScreenPreview
                            .frame(width: 244, height: 136)

                        VStack(alignment: .leading, spacing: 6) {
                            if let zone = hoveredZone {
                                HStack(spacing: 6) {
                                    tileGlyph(zone.glyph, active: false, solidAccent: true)
                                        .frame(width: 20, height: 14)
                                    Text(zone.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                                Text("\(zone.title) · \(zone.sizeText) · \(zone.keys.joined())")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 4) {
                                    ForEach(zone.keys, id: \.self) { k in
                                        KeycapBadge(text: k, minWidth: 20)
                                    }
                                }
                            } else {
                                Text("Drag any window to an edge or corner")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("Hover a zone to inspect its resulting size and shortcut. A translucent Apple-blue preview appears before release.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .opacity(store.config.tilingSnapAreas ? 1.0 : 0.4)
                    .disabled(!store.config.tilingSnapAreas)
                } header: {
                    HStack(spacing: 6) {
                        sectionHeader("Snap Zones Preview")
                        if !store.config.tilingSnapAreas {
                            Text("Disabled")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Section {
                    Group {
                        shortcutGroupHeader("Window")
                        shortcutRow(glyph: .full, title: "Maximize", groups: [["⌃", "⌥", "↩"]])
                        shortcutRow(glyph: .center, title: "Center / Restore", groups: [["⌃", "⌥", "C"], ["⌃", "⌥", "⌫"]])

                        shortcutGroupHeader("Halves")
                        shortcutRow(glyph: .left, title: "Left / Right Half", groups: [["⌃", "⌥", "←"], ["⌃", "⌥", "→"]])
                        shortcutRow(glyph: .top, title: "Top / Bottom Half", groups: [["⌃", "⌥", "↑"], ["⌃", "⌥", "↓"]])

                        shortcutGroupHeader("Quarters")
                        shortcutRow(glyph: .topLeft, title: "Top-Left / Top-Right", groups: [["⌃", "⌥", "U"], ["⌃", "⌥", "I"]])
                        shortcutRow(glyph: .bottomLeft, title: "Bottom-Left / Bottom-Right", groups: [["⌃", "⌥", "J"], ["⌃", "⌥", "K"]])

                        shortcutGroupHeader("Thirds & Display")
                        shortcutRow(glyph: .firstThird, title: "First Third", groups: [["⌃", "⌥", "D"]])
                        shortcutRow(glyph: .display, title: "Next / Prev Display", groups: [["⌃", "⌥", "⌘", "→"], ["⌃", "⌥", "⌘", "←"]])
                    }
                    .opacity(store.config.tilingEnabled ? 1.0 : 0.4)
                    .disabled(!store.config.tilingEnabled)
                } header: {
                    HStack(spacing: 6) {
                        sectionHeader("Default Shortcuts")
                        if !store.config.tilingEnabled {
                            Text("Disabled")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button("Customize…") {
                            NSWorkspace.shared.open(store.configURL)
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        .help("Edit custom tiling shortcuts in ~/.config/logid-c/config.ini")
                    }
                }
            }
            .formStyle(.grouped)

            // Subtle bottom fade hinting at scrollable shortcuts below
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor).opacity(0), Color(nsColor: .windowBackgroundColor).opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 12)
            .allowsHitTesting(false)
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func shortcutGroupHeader(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 2)
    }

    private var snapScreenPreview: some View {
        let rawGap = CGFloat(min(max(store.config.tilingGap, 0), 40))
        let spacing = 3.5 + rawGap * 0.16
        let inset = 6.0 + rawGap * 0.20

        return GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let innerW = max(1, w - inset * 2)
            let innerH = max(1, h - inset * 2)
            let cornerW = max(24, innerW * 0.19)
            let cornerH = max(22, innerH * 0.24)

            ZStack {
                // High-contrast miniature display frame
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.primary.opacity(0.22), lineWidth: 1.25)
                    )

                VStack(spacing: spacing) {
                    // Top row: TL corner | Maximize strip | TR corner
                    HStack(spacing: spacing) {
                        snapZoneCell(zoneTopLeft)
                            .frame(width: cornerW)
                        snapZoneCell(zoneMaximize)
                            .frame(maxWidth: .infinity)
                        snapZoneCell(zoneTopRight)
                            .frame(width: cornerW)
                    }
                    .frame(height: cornerH)

                    // Middle row: Left strip | No-snap center | Right strip
                    HStack(spacing: spacing) {
                        snapZoneCell(zoneLeft)
                            .frame(width: cornerW)

                        ZStack {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(
                                    Color.secondary.opacity(0.32),
                                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                                )
                            Text("No snap")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        snapZoneCell(zoneRight)
                            .frame(width: cornerW)
                    }
                    .frame(maxHeight: .infinity)

                    // Bottom row: BL corner | Bottom strip | BR corner
                    HStack(spacing: spacing) {
                        snapZoneCell(zoneBottomLeft)
                            .frame(width: cornerW)
                        snapZoneCell(zoneBottom)
                            .frame(maxWidth: .infinity)
                        snapZoneCell(zoneBottomRight)
                            .frame(width: cornerW)
                    }
                    .frame(height: cornerH)
                }
                .padding(inset)
                .animation(.easeOut(duration: 0.14), value: store.config.tilingGap)
            }
        }
    }

    private func snapZoneCell(_ zone: SnapZone) -> some View {
        let isHot = hoveredZone == zone
        return tileGlyph(zone.glyph, active: isHot, solidAccent: true)
            .frame(width: 20, height: 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isHot ? Color.accentColor : Color.accentColor.opacity(0.16))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(isHot ? Color.accentColor : Color.accentColor.opacity(0.45), lineWidth: 0.9)
            )
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.1)) {
                    hoveredZone = hovering ? zone : (hoveredZone == zone ? nil : hoveredZone)
                }
            }
    }

    private func tileGlyph(_ kind: TileGlyphKind, active: Bool, solidAccent: Bool = false) -> some View {
        let strokeColor: Color = active ? .white.opacity(0.95) : (solidAccent ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.75))
        let fillColor: Color = active ? .white : Color.accentColor
        let bgColor: Color = active ? .white.opacity(0.15) : Color.accentColor.opacity(0.08)

        return GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(bgColor)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .stroke(strokeColor, lineWidth: 1.1)
                switch kind {
                case .full:
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(fillColor)
                        .padding(2)
                case .left:
                    Rectangle().fill(fillColor).frame(width: w * 0.5).padding(1.5)
                case .right:
                    Rectangle().fill(fillColor).frame(width: w * 0.5).offset(x: w * 0.5).padding(1.5)
                case .top:
                    Rectangle().fill(fillColor).frame(height: h * 0.5).padding(1.5)
                case .bottom:
                    Rectangle().fill(fillColor).frame(height: h * 0.5).offset(y: h * 0.5).padding(1.5)
                case .topLeft:
                    Rectangle().fill(fillColor).frame(width: w * 0.5, height: h * 0.5).padding(1.5)
                case .topRight:
                    Rectangle().fill(fillColor).frame(width: w * 0.5, height: h * 0.5).offset(x: w * 0.5).padding(1.5)
                case .bottomLeft:
                    Rectangle().fill(fillColor).frame(width: w * 0.5, height: h * 0.5).offset(y: h * 0.5).padding(1.5)
                case .bottomRight:
                    Rectangle().fill(fillColor).frame(width: w * 0.5, height: h * 0.5).offset(x: w * 0.5, y: h * 0.5).padding(1.5)
                case .firstThird:
                    Rectangle().fill(fillColor).frame(width: w * 0.36).padding(1.5)
                case .center:
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(fillColor)
                        .frame(width: w * 0.55, height: h * 0.55)
                        .offset(x: w * 0.225, y: h * 0.225)
                case .display:
                    HStack(spacing: 1.5) {
                        Rectangle().fill(strokeColor.opacity(0.35))
                        Rectangle().fill(fillColor)
                    }.padding(2)
                case .undo:
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .stroke(fillColor, style: StrokeStyle(lineWidth: 1, dash: [2, 1]))
                        .padding(2)
                }
            }
        }
    }

    private func shortcutRow(glyph: TileGlyphKind, title: String, groups: [[String]]) -> some View {
        HStack(spacing: 10) {
            tileGlyph(glyph, active: false, solidAccent: true)
                .frame(width: 18, height: 13)
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
            Spacer()
            HStack(spacing: 6) {
                ForEach(Array(groups.enumerated()), id: \.offset) { idx, keys in
                    if idx > 0 {
                        Text("/")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    HStack(spacing: 4) {
                        ForEach(keys, id: \.self) { key in
                            KeycapBadge(text: key, minWidth: 20)
                        }
                    }
                }
            }
        }
    }
}

