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
        case .application: [.appearance, .drawer, .sessions, .shortcuts, .updates]
        case .providers: [.agent]
        case .terminal: [.defaults, .profiles, .themes]
        case .ssh: [.hosts]
        }
    }
}

enum SettingsPage: String {
    case appearance = "Appearance"
    case drawer = "Drawer"
    case sessions = "Sessions"
    case updates = "Updates"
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
            if settingsWindow.isMiniaturized { settingsWindow.deminiaturize(nil) }
            settingsWindow.level = controller.window?.level ?? .normal
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }
        let placement = SettingsSizing()
        // Closing a nonactivating panel can return keyboard focus to another app
        // even when Settings was opened from Caronte's active drawer.
        var style: NSWindow.StyleMask = [.borderless, .resizable, .miniaturizable]
        if !NSApp.isActive { style.insert(.nonactivatingPanel) }
        let panel = SettingsPanel(
            contentRect: NSRect(origin: .zero, size: placement.sizing.minimum),
            styleMask: style, backing: .buffered, defer: false)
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
                .environmentObject(self).environmentObject(providers).nhWindowFocus(neutral: true))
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
    @AppStorage("appearance") private var mode = "System"
    @Environment(\.colorScheme) private var system

    var body: some View {
        VStack(spacing: 0) {
            NHSettingsBar("Caronte Settings", close: close)
            Preferences().padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 28)
        }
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
    @AppStorage("cacheCommandOutput") private var cacheOutput = false
    @State private var selectedProfile: UUID?
    @State private var destination = ""
    private var colors = NHAppearanceSettings()

    private var profile: TerminalProfile {
        workspace.saved.profiles.first { $0.id == selectedProfile } ?? workspace.saved.profiles[0]
    }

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
                if page == .profiles {
                    ProfileManager(selection: Binding(get: { profile.id }, set: { selectedProfile = $0 }))
                } else if page == .themes {
                    NHTerminalThemeBrowser(store: workspace, profile: profile)
                        .padding(6)
                } else {
                    ScrollView {
                        GroupBox(page.rawValue) {
                            VStack(alignment: .leading, spacing: 10) {
                                fields
                            }.padding(page == .appearance ? 0 : 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    }.id(page)
                }
            }
        }
        .onChange(of: workspace.profileToEdit, initial: true) { _, id in
            guard let id else { return }
            selectedProfile = id
            workspace.profileToEdit = nil
        }
        .task(id: providers.preferred) { await providers.refresh() }
    }

    @ViewBuilder private var fields: some View {
        switch page {
        case .sessions:
            NHSessionSettings()
        case .updates:
            UpdateSettings()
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
            Toggle("Cache large command outputs on disk", isOn: $cacheOutput)
                .onChange(of: cacheOutput) { _, enabled in
                    for (id, runtime) in workspace.runtimes where runtime.link.commandHistoryEnabled {
                        runtime.link.configureCommandHistory(enabled: true, scrollback: workspace.saved.style(id).profile.scrollback,
                            cacheLargeResults: enabled)
                    }
                }
            Text("Output may contain sensitive information. The temporary cache is encrypted and cleared when the session ends.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Tracking and notification defaults apply to new local terminals.")
                .font(.caption).foregroundStyle(.secondary)
        case .themes, .profiles:
            EmptyView()  // These pages use the full content area.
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
                if let adapter = ProviderRegistry.shared.find(name), !adapter.settings.isEmpty, let path = providers.paths[name] {
                    NHSetupFormRow(title: "", labelWidth: 64) {
                        NHProviderConnections(provider: name, host: "This Mac", local: true, transport: .init(executable: path))
                    }
                }
            }
        }
    }
}

private struct ProfileManager: View {
    @EnvironmentObject private var workspace: Workspace
    @Binding var selection: UUID
    @State private var removing: TerminalProfile?
    @State private var error = ""
    private var colors = NHAppearanceSettings()

    var body: some View {
        GeometryReader { geometry in
            let narrow = geometry.size.width < 570
            HStack(alignment: .top, spacing: narrow ? 10 : 16) {
                sidebar(narrow: narrow).frame(width: narrow ? 139 : 185)
                Divider()
                if let profile = workspace.saved.profiles.first(where: { $0.id == selection }) {
                    ProfileEditor(
                        profile: binding(for: profile),
                        duplicate: {
                            var copy = profile
                            copy.id = UUID()
                            copy.name += " copy"
                            add(copy)
                        },
                        remove: { removing = profile }
                    ).id(profile.id)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "profile-editor-" + profile.id.uuidString))
                    #endif
                }
            }
        }
        .alert("Remove profile?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { profile in
            Button("Remove", role: .destructive) { remove(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            Text(profile.name)
        }
        .alert("Couldn’t update profile", isPresented: Binding(
            get: { !error.isEmpty }, set: { if !$0 { error = "" } }
        )) {
            Button("OK") {}
        } message: {
            Text(error)
        }
    }

    private func sidebar(narrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Profiles").font(.headline).padding(.top, 6).padding(.leading, 4)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(workspace.saved.profiles) { profile in
                            let selected = selection == profile.id
                            Button {
                                selection = profile.id
                            } label: {
                                HStack(spacing: narrow ? 6 : 10) {
                                    thumbnail(profile, narrow: narrow)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(profile.name).fontWeight(.semibold)
                                        Text(profile.theme).font(.subheadline).foregroundStyle(.secondary)
                                    }.lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, narrow ? 6 : 10).frame(height: narrow ? 52 : 60)
                                .background(selected ? colors.palette.selection : .clear, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .help("\(profile.name) · \(profile.theme)")
                            .id(profile.id)
                        }
                    }
                }
                .onChange(of: selection, initial: true) { _, id in reader.scrollTo(id) }
            }
            Divider()
            Button("New Profile", systemImage: "plus") {
                add(TerminalProfile(name: "Profile \(workspace.saved.profiles.count + 1)"))
            }.buttonStyle(.borderless).padding(8)
                #if DEBUG
                    .background(NHActionMarker(identifier: "new-profile"))
                #endif
        }
    }

    private func thumbnail(_ profile: TerminalProfile, narrow: Bool) -> some View {
        let palette = workspace.saved.palette(for: profile)
        return HStack(spacing: 3) {
            Text("❯").font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(nsColor: ShellPalette.color(palette.foreground)))
            Rectangle().fill(Color(nsColor: ShellPalette.color(palette.cursor)))
                .frame(width: profile.shape == .bar ? 2 : 6, height: profile.shape == .underline ? 2 : 11)
                .frame(height: 11, alignment: .bottom)
        }
        .frame(width: narrow ? 28 : 43, height: narrow ? 26 : 34)
        .background(Color(nsColor: ShellPalette.color(palette.background)), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.secondary.opacity(0.4)))
        .accessibilityHidden(true)
    }

    // A picker can finish dismissing after the selected row changes.
    private func binding(for profile: TerminalProfile) -> Binding<TerminalProfile> {
        Binding {
            workspace.saved.profiles.first { $0.id == profile.id } ?? profile
        } set: { edited in
            var next = workspace.saved
            guard let index = next.profiles.firstIndex(where: { $0.id == profile.id }) else { return }
            next.profiles[index] = edited
            save(next)
        }
    }

    private func add(_ profile: TerminalProfile) {
        var next = workspace.saved
        next.profiles.append(profile)
        save(next, selecting: profile.id)
    }

    private func remove(_ profile: TerminalProfile) {
        var next = workspace.saved
        guard next.profiles.count > 1, let index = next.profiles.firstIndex(of: profile),
            next.terminalCount(using: profile.id) == 0
        else {
            error = "Keep at least one profile and reassign any terminals or panes using this profile first."
            return
        }
        next.profiles.remove(at: index)
        save(next, selecting: next.profiles[min(index, next.profiles.count - 1)].id)
    }

    private func save(_ next: SavedWorkspace, selecting id: UUID? = nil) {
        do {
            try workspace.publish(next)
            if let id { selection = id }
        } catch { self.error = error.localizedDescription }
    }
}

private struct ProfileEditor: View {
    @EnvironmentObject private var workspace: Workspace
    @Binding var profile: TerminalProfile
    let duplicate: () -> Void
    let remove: () -> Void
    @State private var renaming = false
    @State private var name = ""
    @AppStorage("terminalBlocks") private var blocks = false

    private var previewHeight: CGFloat {
        let lines: CGFloat = (profile.blocks ?? blocks) ? 14 : 4
        return min(340, max(100, CGFloat(profile.points) * lines + 24))
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 395
            let palette = workspace.saved.palette(for: profile)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(compact: compact)
                    NHTerminalThemeSample(
                        style: PaneStyle(profile: profile, palette: palette),
                        project: workspace.themePreviewProject
                    ).frame(height: previewHeight)
                    section("Appearance") {
                        row("Color theme", stacked: compact) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(nsColor: ShellPalette.color(palette.background)))
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary.opacity(0.5)))
                                .frame(width: 15, height: 15)
                            NHTerminalThemePicker(store: workspace, profile: profile, selection: $profile.theme)
                        }
                        row("Font", stacked: compact) {
                            NHTerminalFontPicker(family: $profile.family).labelsHidden()
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Stepper("\(profile.points) pt", value: $profile.points, in: 8...48).monospacedDigit()
                        }
                        if !profile.family.isEmpty && !NSFontManager.shared.availableFontFamilies.contains(profile.family) {
                            Text("Using System monospaced until the selected font is available.").font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        row("Cursor", stacked: compact) {
                            Picker("Cursor shape", selection: $profile.shape) {
                                ForEach(TerminalProfile.Shape.allCases, id: \.self) { shape in
                                    Text(shape.rawValue.capitalized).tag(shape)
                                }
                            }.labelsHidden().pickerStyle(.segmented)
                            Toggle("Blink", isOn: $profile.blink).toggleStyle(.checkbox).fixedSize()
                        }
                    }
                    section("Behavior") {
                        row("Scrollback") {
                            Stepper("\(profile.scrollback) lines", value: $profile.scrollback, in: 500...100_000, step: 500)
                                .monospacedDigit()
                        }
                        row("Command blocks", stacked: compact) {
                            Picker("Command blocks", selection: $profile.blocks) {
                                Text("Global").tag(Bool?.none)
                                Text("On").tag(Optional(true))
                                Text("Off").tag(Optional(false))
                            }.labelsHidden().pickerStyle(.segmented)
                        }
                    }
                }
                .padding(.vertical, 5).padding(.horizontal, 3)
            }
        }
        .alert("Rename Profile", isPresented: $renaming) {
            TextField("Profile name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { profile.name = trimmedName }
                .disabled(trimmedName.isEmpty).keyboardShortcut(.defaultAction)
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func header(compact: Bool) -> some View {
        let count = workspace.saved.terminalCount(using: profile.id)
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(profile.name).font(.title2.bold()).lineLimit(1).help(profile.name)
                    Button("Rename Profile", systemImage: "pencil") {
                        name = profile.name
                        renaming = true
                    }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help("Rename Profile")
                }
                Text(count == 0 ? "No terminals assigned" : count == 1 ? "Used by 1 terminal" : "Used by \(count) terminals")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: duplicate) {
                if compact { Image(systemName: "plus.square.on.square") }
                else { Label("Duplicate", systemImage: "plus.square.on.square") }
            }.accessibilityLabel("Duplicate Profile").help("Duplicate Profile")
                #if DEBUG
                    .background(NHActionMarker(identifier: "duplicate-profile"))
                #endif
            Menu {
                Button("Remove Profile…", role: .destructive, action: remove)
                    .disabled(count > 0 || workspace.saved.profiles.count == 1)
                if workspace.saved.profiles.count == 1 {
                    Text("Keep at least one profile.")
                } else if count > 0 {
                    Text("Reassign terminals and panes before removing.")
                }
            } label: {
                Label("Profile actions", systemImage: "ellipsis")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).labelStyle(.iconOnly)
            .frame(width: 30, height: 24)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            .help("Profile actions")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Divider()
            content()
        }
    }

    @ViewBuilder private func row<Control: View>(
        _ title: String, stacked: Bool = false, @ViewBuilder content: @escaping () -> Control
    ) -> some View {
        if stacked {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                HStack { content() }
            }
        } else {
            NHSetupFormRow(title: title, labelWidth: 106, content: content)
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
            workspace.controller.show(focusingContent: true)
        } catch { problem = error.localizedDescription }
    }

}
