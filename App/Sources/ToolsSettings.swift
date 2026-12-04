import PaletteTools
import SwiftUI

/// Settings › Tools: the command palette's tools (`clip ` …), all of them on or off, and each one on its own.
struct ToolsSettings: View {
    @AppStorage(PaletteToolSettings.enabledKey) private var enabled = true
    @State private var disabled = PaletteToolSettings.disabledIDs
    /// The file search's folders; read again after each change.
    @State private var folders = FileSearchAccess.folders
    /// Bumped after a folder is allowed, so the rows read their access again even when the list didn't change.
    @State private var accessChanges = 0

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
                            PaletteToolSettings.followSwitches()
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
            Section {
                ForEach(folders, id: \.self) { folder in
                    HStack(spacing: 8) {
                        Image(systemName: "folder").foregroundStyle(.secondary)
                        Text(verbatim: folder).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if FileSearchAccess.hasAccess(folder) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help(Text("Allowed"))
                        } else {
                            Label("No access", systemImage: "exclamationmark.triangle.fill").labelStyle(.titleAndIcon)
                                .font(.caption).foregroundStyle(.orange)
                            Button("Allow…") { FileSearchAccess.ask(for: folder); folders = FileSearchAccess.folders; accessChanges += 1 }
                        }
                        Button {
                            FileSearchAccess.remove(folder)
                            folders = FileSearchAccess.folders
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help(Text("Remove"))
                    }
                }
                Button("Add Folder…") { FileSearchAccess.ask(for: nil); folders = FileSearchAccess.folders; accessChanges += 1 }
            } header: {
                Text("Files and Folders")
            } footer: {
                Text("Searched with f and a space for files, d for folders, and a few of each without a prefix. piWarden reads only the folders you allow here.")
            }
            .id(accessChanges)
            .disabled(!enabled || disabled.contains("files"))
        }
        .formStyle(.grouped)
        .onChange(of: enabled) { PaletteToolSettings.followSwitches() }
    }
}
