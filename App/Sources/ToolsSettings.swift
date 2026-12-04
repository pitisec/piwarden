import PaletteTools
import SwiftUI

/// Settings › Tools: the command palette's tools (`clip ` …), all of them on or off, and each one on its own.
struct ToolsSettings: View {
    @AppStorage(PaletteToolSettings.enabledKey) private var enabled = true
    @State private var disabled = PaletteToolSettings.disabledIDs

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) {
                    Text("Tools in the command palette")
                    Text("Tools open with their own shortcut (Settings › Shortcuts › Palette tools, ⌥Space at first). Type an app's name or an expression, or a tool's word and a space, like “clip ” for the clipboard.")
                }
            }
            Section {
                ForEach(PaletteToolSettings.all, id: \.id) { tool in
                    Toggle(isOn: Binding(
                        get: { !disabled.contains(tool.id) },
                        set: { on in
                            PaletteToolSettings.set(tool.id, on: on)
                            disabled = PaletteToolSettings.disabledIDs
                        })) {
                        HStack(spacing: 10) {
                            Image(systemName: tool.symbol).foregroundStyle(.secondary).frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(verbatim: tool.name)
                                    ForEach(tool.prefixes, id: \.self) { Keycap(keys: $0) }
                                }
                                Text(verbatim: tool.summary).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("Tools")
            }
            .disabled(!enabled)
        }
        .formStyle(.grouped)
    }
}
