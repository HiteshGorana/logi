import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case mouse = "Mouse"
    case gestures = "Gestures"
    case buttons = "Buttons"
    case keyboard = "Keyboard"
    case tiling = "Tiling"
    case trackpad = "Trackpad"
    case bsp = "BSP"

    var id: String { rawValue }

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

    var body: some View {
        VStack(spacing: 0) {
            // Centered macOS Preferences Top Toolbar Tab Bar
            HStack(spacing: 6) {
                ForEach(SettingsTab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.symbol)
                                .font(.system(size: 18, weight: .regular))
                                .frame(height: 22)
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: selectedTab == tab ? .semibold : .regular))
                        }
                        .frame(width: 72, height: 46)
                        .foregroundStyle(selectedTab == tab ? Color.accentColor : Color.primary.opacity(0.8))
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selectedTab == tab ? Color.primary.opacity(0.08) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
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
                Circle()
                    .fill(store.live.daemonRunning ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 8, height: 8)
                Text(store.live.daemonRunning ? "Daemon Running" : "Daemon Stopped")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !store.statusMessage.isEmpty {
                    Text("· \(store.statusMessage)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button("Reload") {
                    store.load()
                    store.refreshLive()
                    store.statusMessage = "Reloaded from disk"
                }
                .controlSize(.regular)

                Button("Save & Apply") {
                    store.saveAndReload()
                }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 660, height: 540)
    }
}

@main
struct LogidSettingsApp: App {
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Logid-C Settings") {
            PreferencesRootView()
        }
        .windowResizability(.contentSize)
    }
}
