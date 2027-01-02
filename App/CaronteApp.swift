import NHDrawer
import NHTerminalUI
import NHUI
import NHWindows
import SwiftUI
import TerminalKit

@main struct CaronteApp: App {
    @NSApplicationDelegateAdaptor(CaronteDelegate.self) private var delegate
    #if DEBUG
        @StateObject private var workspace = Workspace(
            createInitialShell: CommandLine.arguments.contains("--isolated-terminal"))
    #else
        @StateObject private var workspace = Workspace()
    #endif
    @StateObject private var providers = Providers()
    @AppStorage(SessionCloseChoice.showMenu) private var showMenu = true
    @AppStorage(SessionCloseChoice.count) private var showCount = true
    @AppStorage("appearance") private var appearance = "System"
    private var scheme: ColorScheme? {
        switch appearance {
        case "Light": return .light
        case "Dark": return .dark
        default: return nil
        }
    }

    var body: some Scene {
        Window("Caronte", id: "workspace") {
            Group {
                if let service = workspace.drawer, !workspace.loadFailed {
                    Drawer(workspace: workspace, service: service)
                } else {
                    ContentUnavailableView(
                        "Library unavailable", systemImage: "exclamationmark.triangle",
                        description: Text(
                            workspace.issue ?? "Restore library.json or workspace.json and reopen Caronte."))
                }
            }.onAppear {
                delegate.workspace = workspace
                SoftwareUpdates.shared.start(in: workspace)
                _ = workspace.shortcut
            }
            .environmentObject(providers)
            .preferredColorScheme(scheme)
            .task { await providers.refresh() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1050, height: 680)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Caronte") {
                    let installed = InstalledVersion()
                    NSApplication.shared.orderFrontStandardAboutPanel(options: [
                        .applicationVersion: installed.version,
                        .version: "build \(installed.build)",
                    ])
                }
                UpdateButton()
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { workspace.showSettings(providers) }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("New Terminal…") {
                    workspace.controller.show()
                    workspace.editTerminal()
                }
                .keyboardShortcut("n").disabled(workspace.loadFailed)
                Button("Open SSH Shell…") {
                    workspace.controller.show()
                    workspace.showingSSH = true
                }.keyboardShortcut("k", modifiers: [.command, .shift])
            }
            CommandMenu("Drawer") {
                Button("Show/Hide Drawer") { workspace.controller.toggle() }
                Button("Previous Tab") { workspace.drawer?.cycle(previous: true) }.keyboardShortcut(
                    "[", modifiers: [.command, .shift])
                Button("Next Tab") { workspace.drawer?.cycle() }.keyboardShortcut(
                    "]", modifiers: [.command, .shift])
            }
            CommandMenu("Terminal") {
                Button("Split Right") {
                    if let focus = workspace.commandLayout?.focus {
                        workspace.split(beside: focus, right: true)
                    }
                }.keyboardShortcut("d")
                Button("Split Down") {
                    if let focus = workspace.commandLayout?.focus {
                        workspace.split(beside: focus, right: false)
                    }
                }.keyboardShortcut("d", modifiers: [.command, .shift])
                Button("Close Pane") {
                    if let focus = workspace.commandLayout?.focus { workspace.closePane(focus) }
                }.keyboardShortcut("w", modifiers: [.command, .shift])
                Divider()
                Button("Find…") { workspace.active?.finder.open() }.keyboardShortcut("f")
                Button("Find Next") { workspace.active?.finder.navigate(previous: false) }.keyboardShortcut(
                    "g")
                Button("Find Previous") { workspace.active?.finder.navigate(previous: true) }
                    .keyboardShortcut(
                        "g", modifiers: [.command, .shift])
                Divider()
                Button("Terminal Agent") { workspace.active?.toggleAgent() }.keyboardShortcut("i")
                Button("Explain Screen") { workspace.active?.explain(nil) }
            }
        }
        MenuBarExtra(isInserted:$showMenu) {
            let count = workspace.sessions.background.count
            let attention = workspace.sessions.attention
            if count > 0 {
                Text("\(count) background sessions · \(attention.count) need attention")
                let layouts = workspace.saved.layouts.filter {
                    !workspace.sessions.background.isDisjoint(with:$0.tree.terminals)
                }.sorted {
                    !attention.isDisjoint(with:$0.tree.terminals) && attention.isDisjoint(with:$1.tree.terminals)
                }
                ForEach(Array(layouts.prefix(6))) { layout in
                    let panes = workspace.panes(layout).filter { $0.activity.live }
                    if let target = panes.first(where:{ attention.contains($0.id) }) ?? panes.priorityPane {
                        Button(layout.name + " — " + target.activity.label) { workspace.reveal(target.id) }
                    }
                }
                Divider()
            }
            Button("Show/Hide Drawer") { workspace.controller.toggle() }
            Button("New Terminal…") {
                workspace.controller.show()
                workspace.editTerminal()
            }
            .disabled(workspace.loadFailed)
            Button("Settings…") { workspace.showSettings(providers) }
            Divider()
            UpdateButton()
            Button("Quit Caronte") { NSApp.terminate(nil) }
        } label: {
            HStack {
                Image(systemName:workspace.sessions.attention.isEmpty ? "terminal" : "terminal.fill")
                if showCount && !workspace.sessions.background.isEmpty { Text(String(workspace.sessions.background.count)) }
            }.accessibilityLabel("Caronte, \(workspace.sessions.background.count) background sessions")
        }
    }
}

struct WorkspaceView: View {
    @EnvironmentObject var providers: Providers
    @ObservedObject var workspace: Workspace
    var layoutID: UUID? = nil
    private var layout: TerminalLayout {
        workspace.saved[layout: layoutID ?? workspace.saved.layout.id] ?? workspace.saved.layout
    }

    var body: some View {
        Group {
            if workspace.loadFailed {
                ContentUnavailableView(
                    "Workspace unavailable", systemImage: "exclamationmark.triangle",
                    description: Text(
                        "Recover workspace.json in Application Support/Neural Harmonics/SwiftTerm and reopen Caronte."
                    ))
            } else {
                VStack(spacing: 0) {
                    TerminalToolbar(workspace: workspace, layout: layout, detached: layoutID != nil)
                    branch(workspace.maximized[layout.id].map(TerminalTree.pane) ?? layout.tree)
                }
            }
        }
        .alert(
            item: Binding<Workspace.Confirmation?>(
                get: {
                    guard let action = workspace.confirm, layout.tree.terminals.contains(action.shell.id)
                    else {
                        return nil
                    }
                    return action
                }, set: { workspace.confirm = $0 })
        ) { action in
            let restart: Bool
            switch action.action {
            case .close: restart = false
            case .restart: restart = true
            }
            return Alert(
                title: Text(restart ? "Restart this shell?" : "End this shell?"),
                message: Text(
                    "Running work in this pane will end. Close the window to leave the shell running."),
                primaryButton: .destructive(Text(restart ? "Restart" : "End Shell")) {
                    workspace.execute(action)
                },
                secondaryButton: .cancel())
        }
        .alert(
            "Terminal",
            isPresented: Binding(
                get: { workspace.issue != nil }, set: { if !$0 { workspace.issue = nil } })
        ) {
            Button("OK") { workspace.issue = nil }
        } message: {
            Text(workspace.issue ?? "")
        }
        .background(WindowSetup(workspace: workspace, layoutID: layout.id))
    }

    private func branch(_ tree: TerminalTree) -> AnyView {
        let owner = layout.id
        return AnyView(
            NHTerminalPanes(
                tree: tree,
                changed: { id, ratio in
                    workspace.saved[layout: owner]?.tree.divide(id, fraction: ratio)
                }
            ) { id in
                guard let pane = workspace.runtimes[id], let shell = workspace.saved.paneShell(id) else {
                    return AnyView(EmptyView())
                }
                return AnyView(
                    Pane(workspace: workspace, shell: shell, runtime: pane, link: pane.link)
                        .environmentObject(providers).id(ObjectIdentifier(pane)))
            })
    }
}

private struct TerminalToolbar: View {
    @EnvironmentObject var providers: Providers
    @ObservedObject var workspace: Workspace
    let layout: TerminalLayout
    let detached: Bool

    var body: some View {
        HStack(spacing: 6) {
            if detached {
                NHToolbarButton(title: "Dock terminal", symbol: "arrow.down.left.square") {
                    do { try workspace.dock(.init("layout", layout.id)) }
                    catch { workspace.issue = error.localizedDescription }
                }
            }
            if let runtime = workspace.runtimes[layout.focus], let shell = workspace.saved.paneShell(layout.focus) {
                PaneToolbar(workspace: workspace, shell: shell, runtime: runtime, link: runtime.link,
                    placement: detached ? .detached : .embedded)
            } else {
                Text(layout.name).font(.headline).lineLimit(1).allowsHitTesting(false)
                Spacer(minLength: 0)
            }
            if detached {
                NHWindowActions(window: workspace.windows[layout.id])
            } else {
                NHToolbarButton(title: "Detach terminal", symbol: "arrow.up.right.square") {
                    workspace.detach(providers, layout: layout)
                }
            }
        }
        .padding(.horizontal, 12)
        .modifier(NHBarHeight())
        #if DEBUG
            .background(NHActionMarker(identifier: "terminal-toolbar"))
        #endif
        .background { if detached { NHWindowDragRegion() } }
        .nhBarSurface()
    }
}

private struct WindowSetup: NSViewRepresentable {
    let workspace: Workspace
    let layoutID: UUID

    final class Anchor: NSView {
        var closePane: (() -> Void)?
        private var monitor: Any?
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            handleClose(event) || super.performKeyEquivalent(with: event)
        }

        private func handleClose(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.attachedSheet == nil,
                NSApp.modalWindow == nil else { return false }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard event.charactersIgnoringModifiers?.lowercased() == "w",
                modifiers == .command || modifiers == [.command, .shift] else { return false }
            guard !event.isARepeat else { return true }
            if modifiers == .command {
                window.performClose(nil)
            } else {
                closePane?()
            }
            return true
        }

        private func handle(_ event: NSEvent) -> Bool {
            if handleClose(event) { return true }
            guard let window, event.window === window else { return false }
            if let shell = window.firstResponder as? ShellView {
                return shell.handleAgentKey(event) || shell.handleShellKey(event)
            }
            if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
                let field = (editor.delegate as AnyObject?) as? TerminalFind.Field, let owner = field.owner
            {
                let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
                if event.keyCode == 53, flags.isEmpty {
                    owner.close()
                    return true
                }
                if [36, 76].contains(event.keyCode), flags.isEmpty || flags == .shift {
                    owner.navigate(previous: flags == .shift)
                    return true
                }
            }
            return false
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }
    }
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {
        view.closePane = { [weak workspace, layoutID] in
            guard let workspace, let layout = workspace.saved[layout: layoutID] else { return }
            workspace.closePane(layout.focus)
        }
    }
}
