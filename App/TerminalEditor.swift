import NHDrawer
import NHTerminalUI
import NHUI
import NHWindows
import SwiftUI
import TerminalKit
import UserNotifications

struct TerminalEditor: View {
    @ObservedObject var workspace: Workspace
    private let request: NHEditorCloseRequest?
    private let pane: UUID
    @AppStorage("appearance") private var mode = "System"
    @StateObject private var picker = NHFolderPickerModel()
    @State private var initial: Shell
    @State private var draft: Shell
    @State private var original: Shell?
    @State private var duplicate: Shell?
    @State private var origin: NHDrawerTabID?
    @State private var problem = ""
    @State private var busy = false
    @FocusState private var nameFocused: Bool
    private var appearance = NHAppearanceSettings()

    init(workspace: Workspace, initial: Shell, pane: UUID? = nil, request: NHEditorCloseRequest? = nil) {
        self.pane = pane ?? workspace.saved.layout(for: initial.id)?.focus ?? initial.id
        self.request = request
        self.workspace = workspace
        _initial = State(initialValue: initial)
        _draft = State(initialValue: initial)
        let selected = workspace.drawer?.state.selectedTab
        _origin = State(initialValue: selected?.isGroup == true ? selected?.id : nil)
        _original = State(initialValue: workspace.saved.shells[initial.id])
    }

    private var hosts: [SSHHost] { workspace.saved.availableHosts }

    private var browser: any NHFolderBrowser {
        return NHLocalFolderBrowser()
    }

    private var profile: TerminalProfile {
        let base =
            workspace.saved.profiles.first { $0.id == draft.defaultProfile }
            ?? workspace.saved.profiles[0]
        var result = draft.applyingOverrides(to: base)
        if let state = workspace.saved.owner(of: pane)?.state(pane), state.terminal == draft.id,
           let explicit = workspace.saved.profiles.first(where: { $0.id == state.profile }) {
            result.blocks = draft.applyingOverrides(to: explicit, explicitProfile: true).blocks
        }
        return result
    }

    private var preview: some View {
        let palette = workspace.saved.palettes.first { $0.id == profile.theme } ?? .midnight
        return VStack(alignment: .leading) {
            Text("Live preview").font(.headline)
            Text(draft.title).lineLimit(1)
            NHTerminalThemeSample(
                style: PaneStyle(profile: profile, palette: palette),
                tracking: draft.tracksCommands, directory: draft.folder, project: workspace.themePreviewProject)
            Text("\(profile.name) · \(profile.points) pt · \(palette.id)").foregroundStyle(.secondary)
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 10) {
            NHTerminalSessionFields(
                // AppKit can commit an untouched empty field when focus leaves it.
                name: Binding(
                    get: { draft.name ?? "" },
                    set: { value in
                        if value != (draft.name ?? "") { draft.name = value.isEmpty ? nil : value }
                    }),
                prompt: draft.title,
                hosts: hosts.map { NHSessionHost(id: $0.id, destination: $0.destination) },
                hostID: Binding(
                    get: { draft.remote?.id }, set: { id in draft.remote = hosts.first { $0.id == id } }),
                folder: $draft.folder, shell: $draft.executable, startupCommand: $draft.startupCommand,
                creating: original == nil, nameFocused: $nameFocused
            ) {
                picker.open(browser, initial: draft.folder) { if let path = $0 { draft.folder = path } }
            }
            Divider()
            HStack {
                Text("Appearance").font(.headline)
                Spacer()
                Button("Reset All to Profile") { draft.resetAppearance() }.disabled(
                    !draft.hasAppearanceOverrides)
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
            Text("Command blocks apply to all panes of this terminal. Panes with their own profile keep their appearance.")
                .font(.caption).foregroundStyle(.secondary)
            NHTerminalStyleFields(profile: .constant(profile), item: $draft) { _ in
                NHTerminalThemePicker(
                    store: workspace, profile: profile,
                    selection: Binding(
                        get: { draft.themeOverride ?? "" },
                        set: { draft.themeOverride = $0.isEmpty ? nil : $0 }
                    ), inherits: true, tracking: draft.tracksCommands)
            }
            Divider()
            if draft.remote == nil {
                NHTerminalIntegrationFields(
                    tracking: $draft.integration, notifications: $draft.notifications)
                if draft.tracksCommands && workspace.runtimes[pane]?.link.shellIntegrationEnabled == false {
                    Text("This shell started without command tracking. Restart it when ready to use command blocks.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(
                    "Direct SSH uses your Mac’s OpenSSH configuration. Local command tracking is unavailable."
                )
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
                    .onExitCommand {
                        if picker.missing != nil { picker.cancelCreation() } else { picker.dismiss() }
                    }
            } else {
                HStack {
                    Label(original == nil ? "New Terminal" : "Edit Terminal", systemImage: "terminal").font(
                        .headline)
                    Spacer()
                    NHWindowActions(window: workspace.editorWindow)
                }.nhDragBar(inset: 18).padding([.top, .horizontal], -18)
                GeometryReader { geometry in
                    NHTerminalEditorFields(width: geometry.size.width + 36, busy: busy, preview: preview) {
                        fields
                    }
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(.red).textSelection(.enabled) }
                HStack {
                    Spacer()
                    Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                    Button(original == nil ? "Create and open" : "Save") { submit() }.keyboardShortcut(
                        .defaultAction)
                }.padding(.trailing, 22).disabled(busy)
            }
        }.onAppear {
            request?.handler = cancel
        }.onDisappear { request?.handler = nil }
            .nhWindowFocus(neutral: true)
            .preferredColorScheme(mode == "System" ? nil : mode == "Light" ? .light : .dark)
            .padding(18).frame(
                minWidth: 560, idealWidth: 950, minHeight: 420, idealHeight: 550
            )
            .background(NHMaterialSurface(shape: Rectangle())).interactiveDismissDisabled(
                busy || draft != initial
            )
            .overlay(alignment: .bottomTrailing) {
                if !picker.active { NHResizeHandle().frame(width: 22, height: 22).padding(7) }
            }
            .nhDuplicateTerminal(
                $duplicate, title: { $0.title },
                use: { finish($0, existing: true) }, create: { finish(draft, existing: false) })
    }

    private func dismiss() { workspace.editorWindow?.close() }

    private func cancel() {
        guard !busy else { return }
        if picker.active {
            picker.dismiss()
        } else {
            NHEditorCloseRequest.resolve(dirty: draft != initial, save: submit, discard: dismiss)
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
                    draft.bookmark =
                        draft.remote == nil ? try URL(fileURLWithPath: draft.folder).bookmarkData() : nil
                }
                if draft.remote == nil {
                    if draft.executable.isEmpty { draft.executable = Shell().executable }
                    guard draft.executable.hasPrefix("/"),
                        FileManager.default.isExecutableFile(atPath: draft.executable)
                    else { throw RemoteFailure("Choose an executable shell.") }
                }
                if original == nil, let match = workspace.matchingShell(draft) {
                    duplicate = match
                } else {
                    finish(draft, existing: false)
                }
            } catch { problem = error.localizedDescription }
        }
    }

    private func finish(_ shell: Shell, existing: Bool) {
        do {
            try workspace.finishEditing(shell, original: original, existing: existing, group: origin)
            if shell.notifications == true {
                Task {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                }
            }
            dismiss()
            if original == nil { workspace.controller.show(focusingContent: true) }
        } catch { problem = error.localizedDescription }
    }
}
