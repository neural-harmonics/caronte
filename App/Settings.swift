import NHTerminalUI
import NHUI
import NHWindows
import SwiftUI
import TerminalKit

struct Preferences: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var providers: Providers
    @AppStorage("appearance") private var appearance = "System"
    @AppStorage("drawerDisplay") private var display = ""
    @AppStorage("drawerPresentation") private var presentation = "Center"
    @AppStorage("terminalPreviews") private var previews = true
    @AppStorage("drawerRowHeight") private var rowHeight = 40.0
    @AppStorage("terminalDefaultIntegration") private var integration = true
    @AppStorage("terminalDefaultNotifications") private var notifications = false
    @AppStorage("terminalBlocks") private var blocks = false
    @State private var selected = 0
    @State private var browsing = false
    @State private var removing: TerminalProfile?
    @State private var error = ""

    var body: some View {
        Form {
            Section("Appearance") { NHAppearanceControls(mode: $appearance) }
            Section("Drawer") {
                Picker("Presentation", selection: $presentation) {
                    ForEach(["Center", "Compact", "Left Side", "Right Side"], id: \.self) { Text($0) }
                }
                Picker("Display", selection: $display) {
                    Text("Current display").tag("")
                    ForEach(NSScreen.screens, id: \.nhPlacementKey) { screen in
                        Text(screen.localizedName).tag(screen.nhPlacementKey)
                    }
                    if !display.isEmpty && !NSScreen.screens.contains(where: { $0.nhPlacementKey == display }) {
                        Text("Unavailable display").tag(display)
                    }
                }
                Toggle("Live previews", isOn: $previews)
                Slider(value: $rowHeight, in: 32...92, step: 4) { Text("Row height") }
            }
            Section("Terminal") {
                NHTerminalDefaults(tracking: $integration, notifications: $notifications, blocks: $blocks)
                Text("Tracking and notification defaults apply to new local terminals.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Shell profiles") {
                Picker("Profile", selection: $selected) {
                    ForEach(workspace.saved.profiles.indices, id: \.self) { i in
                        Text(workspace.saved.profiles[i].name).tag(i)
                    }
                }
                ProfileFields(
                    profile: $workspace.saved.profiles[selected], palettes: workspace.saved.palettes)
                HStack {
                    Button("New Profile") {
                        addProfile(TerminalProfile(name: "Profile \(workspace.saved.profiles.count + 1)"))
                    }
                    Button("Duplicate") {
                        var profile = workspace.saved.profiles[selected]
                        profile.id = UUID()
                        profile.name += " copy"
                        addProfile(profile)
                    }
                    Button("Remove…", role: .destructive) { removing = workspace.saved.profiles[selected] }
                        .disabled(workspace.saved.profiles.count < 2)
                }
                Section("Color Themes") {
                    Button("Import iTerm Colors…") { importScheme() }
                    Button("Browse Theme Repository…") { browsing = true }
                        .sheet(isPresented: $browsing) {
                            ThemeBrowser(workspace: workspace, profile: workspace.saved.profiles[selected])
                        }
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
            SSHHostSection(workspace: workspace)
            ShortcutSection(shortcut: workspace.shortcut)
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
        }.formStyle(.grouped).frame(minWidth: 520, idealWidth: 620, minHeight: 420, idealHeight: 610)
            .alert(
                "Remove profile?",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing
            ) { profile in
                Button("Remove", role: .destructive) {
                    let saved = workspace.saved
                    guard saved.profiles.contains(profile), saved.profiles.count > 1,
                        !saved.shells.values.contains(where: { $0.defaultProfile == profile.id }),
                        !saved.layouts.contains(where: {
                            $0.panes?.values.contains(where: { $0.profile == profile.id }) == true
                        })
                    else {
                        error = "Change terminals and panes using this profile before removing it."
                        return
                    }
                    selected = 0
                    workspace.saved.profiles.removeAll { $0.id == profile.id }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text($0.name)
            }
            .onChange(of: workspace.profileToEdit, initial: true) { _, id in
                guard let id, let index = workspace.saved.profiles.firstIndex(where: { $0.id == id }) else {
                    return
                }
                selected = index
                workspace.profileToEdit = nil
            }
            .task(id: providers.preferred) { await providers.refresh() }
    }

    private func addProfile(_ profile: TerminalProfile) {
        var next = workspace.saved
        next.profiles.append(profile)
        do {
            try workspace.publish(next)
            selected = next.profiles.count - 1
            error = ""
        } catch { self.error = error.localizedDescription }
    }

    private func importScheme() {
        let panel = NSOpenPanel()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let palette = try ShellPalette.parse(
                Data(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)
            guard !workspace.saved.palettes.contains(where: { $0.id == palette.id }) else {
                throw RemoteFailure("A palette with this name already exists.")
            }
            var next = workspace.saved
            next.imported.append(palette)
            next.profiles[selected].theme = palette.id
            try workspace.publish(next)
            error = ""
        } catch { self.error = error.localizedDescription }
    }
}

private struct ProfileFields: View {
    @Binding var profile: TerminalProfile
    let palettes: [ShellPalette]
    var body: some View {
        TextField("Name", text: $profile.name)
        NHTerminalStyleFields(profile: $profile, item: Optional<Binding<Shell>>.none) { selection in
            Picker("Color theme", selection: selection) {
                ForEach(palettes) { Text($0.id).tag($0.id) }
            }.labelsHidden()
        }
    }
}

struct SSHSheet: View {
    @EnvironmentObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var destination = ""
    @State private var folder = "~"
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Open SSH Shell", systemImage: "network").font(.title2)
            Text("Connect with your Mac’s OpenSSH configuration. Authenticate in the terminal.")
            Form {
                TextField("SSH alias or user@host", text: $destination)
                TextField("Remote directory", text: $folder)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Connect") {
                    do {
                        let host = try workspace.host(named: destination)
                        let shell = Shell(
                            remote: host, folder: folder, executable: "", integration: false, notifications: false
                        )
                        _ = try shell.directSSH?.arguments(command: nil)
                        try workspace.saveShell(shell, original: nil)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(destination.isEmpty || folder.isEmpty)
            }
        }.padding(24).frame(width: 440)
    }
}

private struct SSHHostSection: View {
    @ObservedObject var workspace: Workspace
    @State private var destination = ""
    @State private var pending: SSHHost?
    @State private var problem = ""

    var body: some View {
        Section("SSH Hosts") {
            ForEach(workspace.saved.availableHosts) { host in
                LabeledContent(host.destination) {
                    Button("Open SSH Shell") { open(host) }
                    Button("Forget Host…") { pending = host }
                }
            }
            ForEach(Set(workspace.saved.shells.values.compactMap(\.unavailableHost)).sorted(), id: \.self) { name in
                LabeledContent(name + " · Unavailable") {
                    Button("Restore Host") { remember(name) }
                }
            }
            HStack {
                TextField("SSH alias or user@host", text: $destination)
                Button("Add Host") { remember(destination) }.disabled(destination.isEmpty)
            }
            Text("Saving a destination is local. Open a shell to connect using SSH.")
                .font(.caption).foregroundStyle(.secondary)
            if !problem.isEmpty { Text(problem).foregroundStyle(.red).textSelection(.enabled) }
        }
        .alert(
            "Forget Host?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { host in
            Button("Forget Host", role: .destructive) {
                do {
                    try workspace.forget(host)
                    problem = ""
                } catch { problem = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Caronte will forget " + $0.destination + ". Existing sessions remain running."
            )
        }
    }

    private func remember(_ name: String) {
        do {
            try workspace.remember(workspace.host(named: name))
            problem = ""
            destination = ""
        } catch { problem = error.localizedDescription }
    }

    private func open(_ host: SSHHost) {
        do {
            try workspace.saveShell(
                Shell(remote: host, folder: "~", executable: "", integration: false, notifications: false),
                original: nil)
            workspace.controller.show()
        } catch { problem = error.localizedDescription }
    }

}

private struct ThemeBrowser: View {
    @ObservedObject var workspace: Workspace
    let profile: TerminalProfile
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var draft: ThemeCollection?
    @State private var folder = ""
    @State private var query = ""
    @State private var selected: String?
    @State private var request: Task<Void, Never>?
    @State private var problem = ""

    private var catalog: ThemeCatalog? {
        if let draft { return try? draft.catalog(folder) }
        return workspace.saved.catalog
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Color Themes").font(.title2)
            HStack {
                TextField("Public HTTPS Git repository", text: $address)
                Button("Connect") { connect() }.disabled(address.isEmpty)
            }.disabled(request != nil)
            if request != nil { ProgressView().controlSize(.small) }
            if let draft {
                Picker("Folder", selection: $folder) {
                    ForEach(draft.folders, id: \.self) { path in
                        Text(path.isEmpty ? "Repository root" : path).tag(path)
                    }
                }.onChange(of: folder) { selected = nil }
            }
            if let catalog {
                Text(
                    "\(catalog.source.repository) · \(catalog.source.revision.prefix(8)) · \(catalog.skipped) skipped"
                )
                .font(.caption).lineLimit(1).truncationMode(.middle)
                TextField("Filter themes", text: $query)
                HStack {
                    List(selection: $selected) {
                        ForEach(
                            catalog.entries.keys.filter {
                                query.isEmpty || $0.localizedCaseInsensitiveContains(query)
                            }
                            .sorted(), id: \.self
                        ) { name in
                            Text(name).tag(name)
                        }
                    }.frame(width: 210)
                    if let selected, let entry = catalog.entries[selected] {
                        VStack {
                            NHTerminalThemeSample(style: PaneStyle(profile: profile, palette: entry.palette))
                            Button("Use \(selected) for \(profile.name)") {
                                apply(entry.palette, catalog: catalog)
                            }
                        }
                    } else {
                        ContentUnavailableView("Select a theme", systemImage: "paintpalette")
                    }
                }
                HStack {
                    if draft != nil {
                        Button("Save Collection") { save(catalog) }
                        Button("Discard Draft") { reset() }
                    } else {
                        Button("Forget Repository", role: .destructive) { save(nil) }
                        Text("Installed themes are kept.").font(.caption)
                    }
                }
            }
            Spacer()
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 740, height: 500)
            .onAppear { reset() }
            .onDisappear { request?.cancel() }
    }

    private func reset() {
        draft = nil
        selected = nil
        address = workspace.saved.catalog?.source.repository ?? ""
        problem = ""
    }

    private func connect() {
        request = Task {
            defer { request = nil }
            do {
                let collection = try await ThemeCollection.connect(address)
                try Task.checkCancellation()
                let previous = workspace.saved.catalog?.source.folder ?? ""
                folder = collection.folders.contains(previous) ? previous : collection.folders.first ?? ""
                draft = collection
                selected = nil
                problem = ""
            } catch { problem = error.localizedDescription }
        }
    }

    private func save(_ catalog: ThemeCatalog?) {
        var next = workspace.saved
        next.catalog = catalog
        do {
            try workspace.publish(next)
            reset()
        } catch { problem = error.localizedDescription }
    }

    private func apply(_ palette: ShellPalette, catalog: ThemeCatalog) {
        var next = workspace.saved
        guard let index = next.profiles.firstIndex(where: { $0.id == profile.id }) else {
            problem = "This profile is no longer available."
            return
        }
        if let existing = next.palettes.first(where: { $0.id == palette.id }) {
            guard existing == palette else {
                problem = "A different theme already uses this name."
                return
            }
        } else {
            next.imported.append(palette)
        }
        next.catalog = catalog
        next.profiles[index].theme = palette.id
        do {
            try workspace.publish(next)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
