import NHDrawer
import NHTerminalUI
import NHUI
import NHWindows
import SwiftUI
import TerminalKit
import UserNotifications

struct TerminalEditor: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @StateObject private var picker = NHFolderPickerModel()
    @State private var draft: Shell
    @State private var original: Shell?
    @State private var duplicate: Shell?
    @State private var problem = ""
    @State private var busy = false
    @FocusState private var nameFocused: Bool
    private var appearance = NHAppearanceSettings()

    init(workspace: Workspace, initial: Shell) {
        self.workspace = workspace
        _draft = State(initialValue: initial)
        _original = State(initialValue: workspace.saved.shells[initial.id])
    }

    private var hosts: [SSHHost] { workspace.saved.availableHosts }

    private var browser: any NHFolderBrowser {
        return NHLocalFolderBrowser()
    }

    private var profile: TerminalProfile {
        let base = workspace.saved.profiles.first { $0.id == draft.defaultProfile } ?? workspace.saved.profiles[0]
        return draft.applyingOverrides(to: base)
    }

    private var preview: some View {
        let palette = workspace.saved.palettes.first { $0.id == profile.theme } ?? .midnight
        return VStack(alignment: .leading) {
            Text("Live preview").font(.headline)
            Text(draft.title).lineLimit(1)
            NHTerminalThemeSample(
                style: PaneStyle(profile: profile, palette: palette),
                tracking: draft.integration != false, directory: draft.folder)
            Text("\(profile.name) · \(profile.points) pt · \(palette.id)").foregroundStyle(.secondary)
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 10) {
            NHTerminalSessionFields(
                name: Binding(get: { draft.name ?? "" }, set: { draft.name = $0 }),
                prompt: draft.title, hosts: hosts.map { NHSessionHost(id: $0.id, destination: $0.destination) },
                hostID: Binding(get: { draft.remote?.id }, set: { id in draft.remote = hosts.first { $0.id == id } }),
                folder: $draft.folder, shell: $draft.executable, startupCommand: $draft.startupCommand,
                creating: original == nil, nameFocused: $nameFocused
            ) {
                picker.open(browser, initial: draft.folder) { if let path = $0 { draft.folder = path } }
            }
            Divider()
            HStack {
                Text("Appearance").font(.headline)
                Spacer()
                Button("Reset All to Profile") { draft.resetAppearance() }.disabled(!draft.hasAppearanceOverrides)
            }
            NHSetupFormRow(title: "Color", labelWidth: 126) {
                NHResourceSwatches(
                    preset: Binding(get: { draft.color ?? .mint }, set: { draft.color = $0 }),
                    custom: $draft.customColor)
            }
            NHSetupFormRow(title: "Default profile", labelWidth: 126) {
                Picker("Default profile", selection: $draft.defaultProfile) {
                    Text("Terminal default").tag(UUID?.none)
                    ForEach(workspace.saved.profiles) { Text($0.name).tag(Optional($0.id)) }
                }.labelsHidden()
            }
            Text("Changes below apply only to this terminal. Panes with their own profile keep it.")
                .font(.caption).foregroundStyle(.secondary)
            NHTerminalStyleFields(profile: .constant(profile), item: $draft) { selection in
                Picker("Color theme", selection: selection) {
                    ForEach(workspace.saved.palettes) { Text($0.id).tag($0.id) }
                }.labelsHidden()
            }
            Divider()
            if draft.remote == nil {
                NHTerminalIntegrationFields(tracking: $draft.integration, notifications: $draft.notifications)
            } else {
                Text("Direct SSH uses your Mac’s OpenSSH configuration. Local command tracking is unavailable.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    var body: some View {
        VStack {
            if let destination = draft.unavailableHost {
                ContentUnavailableView(
                    "SSH host unavailable", systemImage: "network.slash",
                    description: Text("Reconnect " + destination + " in Settings to edit this terminal."))
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            } else if picker.active {
                NHFolderPicker(picker: picker, palette: appearance.palette)
                    .onExitCommand { if picker.missing != nil { picker.cancelCreation() } else { picker.dismiss() } }
            } else {
                HStack {
                    Label(original == nil ? "New Terminal" : "Edit Terminal", systemImage: "terminal").font(.headline)
                    Spacer()
                }.modifier(NHBarHeight()).background(NHWindowDragRegion())
                GeometryReader { geometry in
                    NHTerminalEditorFields(width: geometry.size.width, busy: busy, preview: preview) { fields }
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(.red).textSelection(.enabled) }
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(original == nil ? "Create and open" : "Save") { submit() }.keyboardShortcut(.defaultAction)
                }.disabled(busy)
            }
        }.onAppear { nameFocused = true }.padding(18).frame(
            minWidth: 560, idealWidth: 950, minHeight: 420, idealHeight: 550
        )
        .background(NHMaterialSurface(shape: Rectangle())).interactiveDismissDisabled(busy)
        .alert(
            "A matching terminal already exists",
            isPresented: Binding(
                get: { duplicate != nil },
                set: { if !$0 { duplicate = nil } }), presenting: duplicate
        ) { existing in
            Button("Use existing") { finish(existing, existing: true) }
            Button("Create another") { finish(draft, existing: false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text($0.title)
        }
    }

    private func submit() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let name = draft.name?.trimmingCharacters(in: .whitespacesAndNewlines)
                draft.name = name?.isEmpty == true ? nil : name
                draft.startupCommand = try NHTerminalValidation.startup(draft.startupCommand)
                if let ssh = draft.directSSH {
                    _ = try ssh.arguments(command: draft.startupCommand)
                    draft.bookmark = nil
                    draft.integration = false
                    draft.notifications = false
                } else if draft.folder != original?.folder {
                    draft.folder = try await browser.validate(draft.folder)
                    draft.bookmark = draft.remote == nil ? try URL(fileURLWithPath: draft.folder).bookmarkData() : nil
                }
                if draft.remote == nil {
                    if draft.executable.isEmpty { draft.executable = Shell().executable }
                    guard draft.executable.hasPrefix("/"),
                        FileManager.default.isExecutableFile(atPath: draft.executable)
                    else { throw RemoteFailure("Choose an executable shell.") }
                }
                if original == nil,
                    let match = workspace.saved.shells.values.first(where: {
                        $0.id != draft.id && $0.unavailableHost == nil && $0.folder == draft.folder
                            && $0.remote?.id == draft.remote?.id && $0.executable == draft.executable
                            && $0.startupCommand == draft.startupCommand
                    })
                {
                    duplicate = match
                } else {
                    finish(draft, existing: false)
                }
            } catch { problem = error.localizedDescription }
        }
    }

    private func finish(_ shell: Shell, existing: Bool) {
        do {
            let resource = NHDrawerResourceID("terminal", shell.id)
            if existing {
                guard workspace.saved.shells[shell.id] == shell else { throw NHDrawerError.stale }
                try workspace.open(resource)
            } else {
                try workspace.saveShell(shell, original: original)
            }
            if original == nil, let drawer = workspace.drawer, drawer.state.selectedTab.isGroup {
                try drawer.linkResource(resource, to: drawer.state.selection)
            }
            if shell.notifications == true {
                Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) }
            }
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
