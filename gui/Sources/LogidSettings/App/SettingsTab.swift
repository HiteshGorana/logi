import SwiftUI

enum SettingsTab: Int, CaseIterable, Identifiable {
    case mouse = 1
    case gestures = 2
    case buttons = 3
    case keyboard = 4
    case trackpad = 5
    case tiling = 6
    case bsp = 7
    case radial = 8
    case daemon = 9
    case settings = 10

    var id: Int { rawValue }

    var isSystemTab: Bool {
        switch self {
        case .tiling, .bsp, .radial, .daemon, .settings: return true
        default: return false
        }
    }

    var title: String {
        switch self {
        case .mouse:    return "Mouse"
        case .gestures: return "Gestures"
        case .buttons:  return "Buttons"
        case .keyboard: return "Keyboard"
        case .trackpad: return "Trackpad"
        case .tiling:   return "Tiling"
        case .bsp:      return "BSP"
        case .radial:   return "Radial"
        case .daemon:   return "Daemon"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .mouse:    return "computermouse.fill"
        case .gestures: return "arrow.up.and.down.and.arrow.left.and.right"
        case .buttons:  return "button.horizontal.top.press.fill"
        case .keyboard: return "keyboard.fill"
        case .trackpad: return "rectangle.and.hand.point.up.left.filled"
        case .tiling:   return "rectangle.lefthalf.inset.filled"
        case .bsp:      return "rectangle.3.group.fill"
        case .radial:   return "target"
        case .daemon:   return "gearshape.2.fill"
        case .settings: return "slider.horizontal.3"
        }
    }
}

struct TabBarPillButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isHovered: Bool
    let isFocused: Bool

    func makeBody(configuration: Configuration) -> some View {
        let fillOpacity: Double = {
            if configuration.isPressed { return 0.14 }
            if isSelected { return 0.09 }
            if isHovered { return 0.05 }
            return 0.0
        }()

        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(fillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isFocused ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .animation(.easeInOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeInOut(duration: 0.12), value: isHovered)
            .animation(.easeInOut(duration: 0.12), value: isSelected)
    }
}

