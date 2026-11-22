import AppKit
import SwiftUI

enum SettingsTab: Int, CaseIterable, Identifiable {
    case mouse = 1
    case gestures = 2
    case buttons = 3
    case keyboard = 4
    case tiling = 5
    case trackpad = 6
    case bsp = 7

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .mouse:    return "Mouse"
        case .gestures: return "Gestures"
        case .buttons:  return "Buttons"
        case .keyboard: return "Keyboard"
        case .tiling:   return "Tiling"
        case .trackpad: return "Trackpad"
        case .bsp:      return "BSP"
        }
    }

    var symbol: String {
        switch self {
        case .mouse:    return "computermouse.fill"
        case .gestures: return "hand.draw.fill"
        case .buttons:  return "button.horizontal.top.press.fill"
        case .keyboard: return "keyboard.fill"
        case .tiling:   return "rectangle.split.2x2.fill"
        case .trackpad: return "rectangle.and.hand.point.up.left.filled"
        case .bsp:      return "square.grid.2x2.fill"
        }
    }
}

struct PreferencesRootView: View {
    @StateObject private var store = ConfigStore()
    @State private var selectedTab: SettingsTab = .mouse
    @State private var hoveredTab: SettingsTab? = nil

    var body: some View {
        VStack(spacing: 0) {
            // Centered macOS Preferences Top Toolbar Tab Bar (Sonoma / Sequoia style)
            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    let isHovered = hoveredTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.12)) {
                            selectedTab = tab
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.symbol)
                                .font(.system(size: 18, weight: .regular))
                                .symbolRenderingMode(.hierarchical)
                                .frame(height: 22)
                            Text(tab.title)
                                .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                        }
                        .frame(width: 74, height: 48)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.82))
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    isSelected
                                        ? Color.primary.opacity(0.09)
                                        : (isHovered ? Color.primary.opacity(0.04) : Color.clear)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(tab.rawValue)")), modifiers: .command)
                    .help("\(tab.title) (⌘\(tab.rawValue))")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Active Tab Content (Inset Grouped Form)
            Group {
                switch selectedTab {
                case .mouse:    MouseTabView(store: store)
                case .gestures: GesturesTabView(store: store)
                case .buttons:  ButtonsTabView(store: store)
                case .keyboard: KeyboardTabView(store: store)
                case .tiling:   TilingTabView(store: store)
                case .trackpad: TrackpadTabView(store: store)
                case .bsp:      BSPTabView(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Compact Native Footer Bar
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.live.daemonRunning ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 7, height: 7)
                    Text(store.live.daemonRunning ? "Daemon Active" : "Daemon Stopped")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let bat = store.live.battery {
                    Divider().frame(height: 12)
                    Label("\(bat)%", systemImage: store.live.charging ? "battery.100.bolt" : "battery.75")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(bat <= 20 ? .red : .secondary)
                }

                if !store.statusMessage.isEmpty {
                    Divider().frame(height: 12)
                    Text(store.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .transition(.opacity)
                }

                Spacer()

                Button("Reload") {
                    store.load()
                    store.refreshLive()
                    withAnimation { store.statusMessage = "Reloaded" }
                }
                .keyboardShortcut("r", modifiers: .command)
                .controlSize(.regular)

                Button("Save & Apply") {
                    withAnimation { store.saveAndReload() }
                }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 680, height: 560)
    }
}

@main
struct LogidSettingsApp: App {
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        Window("Logid-C Settings", id: "settings") {
            PreferencesRootView()
        }
        .windowResizability(.contentSize)
    }
}
