import AppKit
import SwiftUI

struct SettingsTabView: View {
    @ObservedObject var store: ConfigStore
    @AppStorage("appTheme") private var appThemeRaw: String = AppTheme.system.rawValue
    @AppStorage("dismissedFirstRunChecklist") private var dismissedChecklist: Bool = false

    private var selectedTheme: Binding<AppTheme> {
        Binding(
            get: { AppTheme(rawValue: appThemeRaw) ?? .system },
            set: { newTheme in
                appThemeRaw = newTheme.rawValue
                newTheme.apply()
            }
        )
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(
                        symbol: selectedTheme.wrappedValue.symbolName,
                        color: .indigo
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("App Settings")
                            .font(.system(size: 15, weight: .medium))
                        Text("Appearance and preferences for Logid-C Settings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Appearance") {
                Picker("Theme", selection: selectedTheme) {
                    ForEach(AppTheme.allCases) { theme in
                        Label(theme.title, systemImage: theme.symbolName)
                            .tag(theme)
                    }
                }
                .pickerStyle(.segmented)

                Text("System follows your macOS Light/Dark appearance automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Interface") {
                Toggle("Show setup checklist banner", isOn: Binding(
                    get: { !dismissedChecklist },
                    set: { dismissedChecklist = !$0 }
                ))
            }

            Section("Configuration File") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Config Path")
                            .font(.body)
                        Text(store.configURL.path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Reveal") {
                        NSWorkspace.shared.activateFileViewerSelecting([store.configURL])
                    }
                    Button("Open") {
                        NSWorkspace.shared.open(store.configURL)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}
