import SwiftUI
import TerminalKit

struct Preferences: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var providers: Providers
    @AppStorage("appearance") private var appearance = "System"
    @State private var selected = 0
    @State private var error = ""

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented)
            Section("Shell profiles") {
                Picker("Profile", selection: $selected) {
                    ForEach(workspace.saved.profiles.indices, id: \.self) { i in
                        Text(workspace.saved.profiles[i].name).tag(i)
                    }
                }
                ProfileFields(profile: $workspace.saved.profiles[selected], palettes: workspace.saved.palettes)
                HStack {
                    Button("New Profile") {
                        workspace.saved.profiles.append(TerminalProfile(name: "Profile \(workspace.saved.profiles.count + 1)"))
                        selected = workspace.saved.profiles.count - 1
                    }
                    Button("Import iTerm Colors…") { importScheme() }
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
            Section("Terminal Agent") {
                ForEach(ProviderRegistry.shared.names, id: \.self) { name in
                    LabeledContent(name) {
                        Text(providers.paths[name] ?? "Unavailable").lineLimit(1).truncationMode(.middle)
                        Button("Choose…") {
                            let panel = NSOpenPanel()
                            panel.showsHiddenFiles = true
                            if panel.runModal() == .OK, let file = panel.url {
                                providers.preferred[name] = file.path
                            }
                        }
                        Button("Reset") { providers.preferred[name] = nil }
                    }
                }
            }
        }.formStyle(.grouped).frame(width: 545, height: 610)
            .task(id: providers.preferred) { await providers.refresh() }
    }

    private func importScheme() {
        let panel = NSOpenPanel()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let palette = try ShellPalette.parse(Data(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)
            guard !workspace.saved.palettes.contains(where: { $0.id == palette.id }) else {
                throw RemoteFailure("A palette with this name already exists.")
            }
            workspace.saved.imported.append(palette)
            workspace.saved.profiles[selected].theme = palette.id
            error = ""
        } catch { self.error = error.localizedDescription }
    }
}

private struct ProfileFields: View {
    @Binding var profile: TerminalProfile
    let palettes: [ShellPalette]
    var body: some View {
        TextField("Name", text: $profile.name)
        Picker("Colors", selection: $profile.theme) {
            ForEach(palettes) { Text($0.id).tag($0.id) }
        }
        Picker("Font", selection: $profile.family) {
            Text("System monospaced").tag("")
            ForEach(NSFontManager.shared.availableFontFamilies, id: \.self) { Text($0) }
        }
        Stepper("Size  \(profile.points) pt", value: $profile.points, in: 8...48)
        Picker("Cursor", selection: $profile.shape) {
            ForEach(TerminalProfile.Shape.allCases, id: \.self) { Text($0.rawValue.capitalized) }
        }.pickerStyle(.segmented)
        Toggle("Blink cursor", isOn: $profile.blink)
        Stepper("Scrollback  \(profile.scrollback) lines", value: $profile.scrollback, in: 100...100000, step: 100)
    }
}

struct SSHSheet: View {
    @EnvironmentObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var destination = ""
    @State private var folder = "/"
    @State private var busy = false
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Open SSH Shell", systemImage: "network").font(.title2)
            Text("Use a trusted SSH alias or user@host with key authentication. Connecting installs or updates the remote helper under ~/.osx-assistant.")
            Form {
                TextField("Destination", text: $destination)
                TextField("Remote directory", text: $folder)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Connect") {
                    busy = true
                    let name = destination
                    Task {
                        defer { busy = false }
                        do {
                            let host = try await Task.detached {
                                try RemoteHelperManager(destination: name).connect(nil).host(name)
                            }.value
                            workspace.split(beside: workspace.saved.layout.focus, right: true,
                                            shell: Shell(remote: host, folder: folder, executable: ""))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }.keyboardShortcut(.defaultAction).disabled(destination.isEmpty || !folder.hasPrefix("/"))
            }
        }.padding(24).frame(width: 440).disabled(busy).interactiveDismissDisabled(busy)
    }
}
