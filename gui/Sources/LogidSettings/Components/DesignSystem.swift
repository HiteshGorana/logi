import SwiftUI

enum DS {
    static let sectionFont = Font.system(size: 11, weight: .semibold)
    static let rowTitleFont = Font.system(size: 15, weight: .medium)
    static let rowSubtextFont = Font.system(size: 12)
    static let monoPathFont = Font.system(size: 11.5, design: .monospaced)

    static func cardFill(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.055)
            : Color(nsColor: .controlBackgroundColor)
    }

    static func cardBorder(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.12)
            : Color.black.opacity(0.08)
    }

    static func secondaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.72)
            : Color.secondary
    }

    static func rowVerticalPadding(compact: Bool) -> CGFloat {
        compact ? 7 : 11
    }
}

struct SettingsSectionHeader: View {
    let title: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(title.uppercased())
            .font(DS.sectionFont)
            .tracking(0.6)
            .foregroundStyle(DS.secondaryText(for: scheme))
            .padding(.leading, 4)
            .padding(.bottom, 4)
    }
}

struct SettingsCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DS.cardFill(for: scheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(DS.cardBorder(for: scheme), lineWidth: 1)
        )
    }
}
