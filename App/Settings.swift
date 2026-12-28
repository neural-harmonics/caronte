import NHTerminalUI
import NHUI
import NHWindows
import SwiftUI
import TerminalKit

private struct SettingsSizing: NHWindowSizePolicy {
    let sizing = NHDetachedWindowSizing(identity: "Caronte.settings", minimum: CGSize(width: 660, height: 470))

    func minimum(in screen: CGRect) -> CGSize {
        CGSize(width: min(screen.width, sizing.minimum.width), height: min(screen.height, sizing.minimum.height))
    }

    func frame(in screen: CGRect, defaults: UserDefaults) -> CGRect {
        // Settings starts at its minimum instead of the proportional detached-window size.
        var size = sizing.minimum
        if let saved = defaults.array(forKey: sizing.key) as? [Double], saved.count == 2,
            saved.allSatisfy({ $0.isFinite && $0 > 0 })
        {
            size = CGSize(width: saved[0], height: saved[1])
        }
        return sizing.frame(in: screen, preferred: size)
    }

    func save(_ size: CGSize, defaults: UserDefaults) {
        sizing.save(size, defaults: defaults)
    }
}

private final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var didClose: (() -> Void)?

    override func performClose(_ sender: Any?) {
        guard attachedSheet == nil else { return }
        close()
    }

    override func close() {
        super.close()
        contentView = nil
        didClose?()
        didClose = nil
    }
}

enum SettingsTab: String, CaseIterable {
    case application = "Application"
    case providers = "Providers"
    case terminal = "Terminal"
    case ssh = "SSH Hosts"

    var pages: [SettingsPage] {
        switch self {
        case .application: [.appearance, .drawer, .shortcuts]
        case .providers: [.agent]
        case .terminal: [.defaults, .profiles, .themes]
        case .ssh: [.hosts]
        }
    }
}

enum SettingsPage: String {
    case appearance = "Appearance"
    case drawer = "Drawer"
    case shortcuts = "Shortcuts"
    case agent = "Terminal Agent"
    case defaults = "Defaults"
    case profiles = "Profiles"
    case themes = "Color Themes"
    case hosts = "Hosts"

    var tab: SettingsTab { SettingsTab.allCases.first { $0.pages.contains(self) } ?? .application }
}

extension Workspace {
    func showSettings(_ providers: Providers, page: SettingsPage? = nil, profile: UUID? = nil) {
        if let page { settingsPage = page } else if settingsWindow == nil { settingsPage = .appearance }
        if let profile { profileToEdit = profile }
        if let settingsWindow {
            settingsWindow.level = controller.window?.level ?? .normal
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }
        let placement = SettingsSizing()
        let panel = SettingsPanel(
            contentRect: NSRect(origin: .zero, size: placement.sizing.minimum),
            styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Settings"
        panel.level = controller.window?.level ?? .normal
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.didClose = { [weak self] in self?.settingsWindow = nil }
        let host = NSHostingView(
            rootView: SettingsContent { [weak panel] in panel?.performClose(nil) }
                .environmentObject(self).environmentObject(providers))
        // A root NSHostingView resets the panel's minimum during layout, even with sizing disabled.
        host.sizingOptions = []
        let container = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container
        panel.nhRestorePlacement(
            placement.sizing.identity, minimum: placement.sizing.minimum,
            origin: NSApp.keyWindow?.screen ?? controller.window?.screen, custom: placement)
        settingsWindow = panel
        panel.makeKeyAndOrderFront(nil)
    }
}

struct SettingsContent: View {
    let close: () -> Void
    @FocusState private var doneFocused: Bool
    @AppStorage("appearance") private var mode = "System"
    @Environment(\.colorScheme) private var system

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Settings", systemImage: "gearshape").font(.headline).allowsHitTesting(false)
                Spacer()
                Button("Done", action: close).buttonStyle(.borderedProminent).keyboardShortcut(.cancelAction)
                    .focused($doneFocused)
            }.nhDragBar(inset: 18)
            Preferences().padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 28)
        }
        .onAppear { doneFocused = true }
        .background(NHMaterialSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .overlay(alignment: .bottomTrailing) { NHResizeHandle().frame(width: 22, height: 22).padding(7) }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .modifier(SettingsAppearance())
        .environment(\.colorScheme, mode == "System" ? system : mode == "Light" ? .light : .dark)
        .preferredColorScheme(mode == "System" ? nil : mode == "Light" ? .light : .dark)
    }
}

private struct SettingsAppearance: ViewModifier {
    private var colors = NHAppearanceSettings()
    func body(content: Content) -> some View { content.tint(colors.palette.accent) }
}

private struct Preferences: View {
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
    @State private var destination = ""
    @State private var browser = ThemeDraft()
    private var colors = NHAppearanceSettings()
    @State private var removing: TerminalProfile?
    @State private var error = ""

    private var page: SettingsPage { workspace.settingsPage }

    var body: some View {
        VStack(spacing: 12) {
            Picker(
                "Settings section",
                selection: Binding(
                    get: { page.tab }, set: { workspace.settingsPage = $0.pages[0] }
                )
            ) {
                ForEach(SettingsTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 680)

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(page.tab.pages, id: \.self) { item in
                        Button {
                            workspace.settingsPage = item
                        } label: {
                            Text(item.rawValue)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                                .background(
                                    page == item ? colors.palette.selection : .clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(page == item ? .isSelected : [])
                    }
                    Spacer()
                }.frame(width: 136)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        GroupBox(page.rawValue) {
                            VStack(alignment: .leading, spacing: 10) {
                                fields
                                if !error.isEmpty && [.profiles, .themes].contains(page) {
                                    Text(error).foregroundStyle(.red).textSelection(.enabled)
                                }
                            }.padding(page == .appearance ? 0 : 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if page == .themes {
                            ThemeBrowser(
                                workspace: workspace, profile: workspace.saved.profiles[selected],
                                draftState: browser)
                        }
                    }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                }.id(page)
            }
        }
        .onAppear { browser.address = workspace.saved.catalog?.source.repository ?? "" }
        .onDisappear { browser.request?.cancel() }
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

    @ViewBuilder private var fields: some View {
        switch page {
        case .appearance:
            NHAppearanceControls(mode: $appearance)
        case .drawer:
            NHSetupFormRow(title: "Presentation") {
                Picker("Presentation", selection: $presentation) {
                    ForEach(["Center", "Compact", "Left Side", "Right Side"], id: \.self) { Text($0) }
                }.labelsHidden()
            }
            NHSetupFormRow(title: "Display") {
                Picker("Display", selection: $display) {
                    Text("Current display").tag("")
                    ForEach(NSScreen.screens, id: \.nhPlacementKey) { screen in
                        Text(screen.localizedName).tag(screen.nhPlacementKey)
                    }
                    if !display.isEmpty && !NSScreen.screens.contains(where: { $0.nhPlacementKey == display }) {
                        Text("Unavailable display").tag(display)
                    }
                }.labelsHidden()
            }
            NHSetupFormRow(title: "Live previews") {
                Toggle("Live previews", isOn: $previews).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            NHSetupFormRow(title: "Row height") {
                Slider(value: $rowHeight, in: 32...92, step: 4) { Text("Row height") }.labelsHidden()
                    .frame(maxWidth: 320)
                Text("\(Int(rowHeight)) pt").monospacedDigit()
            }
        case .shortcuts:
            ShortcutSection(shortcut: workspace.shortcut)
        case .defaults:
            NHTerminalDefaults(tracking: $integration, notifications: $notifications, blocks: $blocks)
            Text("Tracking and notification defaults apply to new local terminals.")
                .font(.caption).foregroundStyle(.secondary)
        case .profiles, .themes:
            NHSetupFormRow(title: "Profile", labelWidth: 126) {
                Picker("Profile", selection: $selected) {
                    ForEach(workspace.saved.profiles.indices, id: \.self) { i in
                        Text(workspace.saved.profiles[i].name).tag(i)
                    }
                }.labelsHidden()
            }
            if page == .profiles {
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
            } else {
                NHSetupFormRow(title: "Current theme", labelWidth: 126) {
                    Text(workspace.saved.profiles[selected].theme).foregroundStyle(.secondary)
                    Spacer()
                    Button("Import iTerm Colors…") { importScheme() }
                }
            }
        case .hosts:
            SSHHostSection(workspace: workspace, destination: $destination)
        case .agent:
            ForEach(ProviderRegistry.shared.names, id: \.self) { name in
                NHSetupFormRow(title: name, labelWidth: 64) {
                    Text(providers.paths[name] ?? "Unavailable").lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled).help(providers.paths[name] ?? "Unavailable")
                        .frame(maxWidth: .infinity, alignment: .leading)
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
        NHSetupFormRow(title: "Name", labelWidth: 126) {
            TextField("Name", text: $profile.name).labelsHidden()
        }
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
    @Binding var destination: String
    @State private var pending: SSHHost?
    @State private var problem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(workspace.saved.availableHosts) { host in
                HStack {
                    Text(host.destination).lineLimit(1).truncationMode(.middle).help(host.destination)
                    Spacer()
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

@Observable private final class ThemeDraft {
    var address = ""
    var draft: ThemeCollection?
    var folder = ""
    var query = ""
    var selected: String?
    var request: Task<Void, Never>?
    var problem = ""
}

private struct ThemeBrowser: View {
    @ObservedObject var workspace: Workspace
    let profile: TerminalProfile
    @Bindable var draftState: ThemeDraft

    private var catalog: ThemeCatalog? {
        if let collection = draftState.draft { return try? collection.catalog(draftState.folder) }
        return workspace.saved.catalog
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Theme repository").font(.headline)
            HStack {
                TextField("Public HTTPS Git repository", text: $draftState.address)
                Button("Connect") { connect() }.disabled(draftState.address.isEmpty)
            }.disabled(draftState.request != nil)
            if draftState.request != nil { ProgressView().controlSize(.small) }
            if let collection = draftState.draft {
                Picker("Folder", selection: $draftState.folder) {
                    ForEach(collection.folders, id: \.self) { path in
                        Text(path.isEmpty ? "Repository root" : path).tag(path)
                    }
                }.onChange(of: draftState.folder) { draftState.selected = nil }
            }
            if let catalog {
                Text(
                    "\(catalog.source.repository) · \(catalog.source.revision.prefix(8)) · \(catalog.skipped) skipped"
                )
                .font(.caption).lineLimit(1).truncationMode(.middle)
                TextField("Filter themes", text: $draftState.query)
                HStack {
                    List(selection: $draftState.selected) {
                        ForEach(
                            catalog.entries.keys.filter {
                                draftState.query.isEmpty || $0.localizedCaseInsensitiveContains(draftState.query)
                            }
                            .sorted(), id: \.self
                        ) { name in
                            Text(name).tag(name)
                        }
                    }.frame(minWidth: 125, idealWidth: 190, maxWidth: 210)
                    if let theme = draftState.selected, let entry = catalog.entries[theme] {
                        VStack {
                            NHTerminalThemeSample(
                                style: PaneStyle(profile: profile, palette: entry.palette),
                                directory: "~/Projects/Caronte")
                            Button("Use \(theme) for \(profile.name)") {
                                apply(entry.palette, catalog: catalog)
                            }
                        }
                    } else {
                        ContentUnavailableView("Select a theme", systemImage: "paintpalette")
                    }
                }.frame(height: 240)
                HStack {
                    if draftState.draft != nil {
                        Button("Save Collection") { save(catalog) }
                        Button("Discard Draft") { reset() }
                    } else {
                        Button("Forget Repository", role: .destructive) { save(nil) }
                        Text("Installed themes are kept.").font(.caption)
                    }
                }
            }
            if !draftState.problem.isEmpty { Text(draftState.problem).foregroundStyle(.red) }
        }
    }

    private func reset() {
        draftState.draft = nil
        draftState.selected = nil
        draftState.address = workspace.saved.catalog?.source.repository ?? ""
        draftState.problem = ""
    }

    private func connect() {
        draftState.request = Task {
            defer { draftState.request = nil }
            do {
                let collection = try await ThemeCollection.connect(draftState.address)
                try Task.checkCancellation()
                let previous = workspace.saved.catalog?.source.folder ?? ""
                draftState.folder = collection.folders.contains(previous) ? previous : collection.folders.first ?? ""
                draftState.draft = collection
                draftState.selected = nil
                draftState.problem = ""
            } catch { draftState.problem = error.localizedDescription }
        }
    }

    private func save(_ catalog: ThemeCatalog?) {
        var next = workspace.saved
        next.catalog = catalog
        do {
            try workspace.publish(next)
            reset()
        } catch { draftState.problem = error.localizedDescription }
    }

    private func apply(_ palette: ShellPalette, catalog: ThemeCatalog) {
        var next = workspace.saved
        guard let index = next.profiles.firstIndex(where: { $0.id == profile.id }) else {
            draftState.problem = "This profile is no longer available."
            return
        }
        if let existing = next.palettes.first(where: { $0.id == palette.id }) {
            guard existing == palette else {
                draftState.problem = "A different theme already uses this name."
                return
            }
        } else {
            next.imported.append(palette)
        }
        next.catalog = catalog
        next.profiles[index].theme = palette.id
        do {
            try workspace.publish(next)
            reset()
        } catch { draftState.problem = error.localizedDescription }
    }
}
