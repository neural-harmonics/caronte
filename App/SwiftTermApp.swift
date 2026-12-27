import SwiftUI
import TerminalKit

@main struct SwiftTermApp: App {
    @StateObject private var workspace = Workspace()
    @StateObject private var providers = Providers()
    @AppStorage("appearance") private var appearance = "System"
    private var scheme: ColorScheme? {
        switch appearance {
        case "Light": return .light
        case "Dark": return .dark
        default: return nil
        }
    }

    var body: some Scene {
        Window("SwiftTerm", id: "workspace") {
            WorkspaceView(workspace: workspace)
                .environmentObject(providers)
                .preferredColorScheme(scheme)
                .task { await providers.refresh() }
        }
        .defaultSize(width: 1050, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Local Shell") {
                    workspace.split(beside: workspace.saved.layout.focus, right: true, shell: Shell())
                }.keyboardShortcut("n")
                Button("Open SSH Shell…") { workspace.showingSSH = true }.keyboardShortcut("k", modifiers: [.command,.shift])
            }
            CommandMenu("Terminal") {
                Button("Split Right") { workspace.split(beside: workspace.saved.layout.focus, right: true) }.keyboardShortcut("d")
                Button("Split Down") { workspace.split(beside: workspace.saved.layout.focus, right: false) }.keyboardShortcut("d", modifiers: [.command,.shift])
                Button("End Pane…") { workspace.confirm = .close(workspace.saved.layout.focus) }.keyboardShortcut("w", modifiers: [.command,.shift])
                Divider()
                Button("Find…") { workspace.active?.finder.open() }.keyboardShortcut("f")
                Button("Find Next") { workspace.active?.finder.navigate(previous: false) }.keyboardShortcut("g")
                Button("Find Previous") { workspace.active?.finder.navigate(previous: true) }.keyboardShortcut("g", modifiers: [.command,.shift])
                Divider()
                Button("Terminal Agent") { workspace.active?.toggleAgent() }.keyboardShortcut("i")
                Button("Explain Screen") { workspace.active?.explain(nil) }
            }
        }
        Settings {
            Preferences().environmentObject(workspace).environmentObject(providers).preferredColorScheme(scheme)
        }
    }
}

struct WorkspaceView: View {
    @EnvironmentObject var providers: Providers
    @ObservedObject var workspace: Workspace
    @State private var previews = false

    var body: some View {
        Group {
            if workspace.loadFailed {
                ContentUnavailableView("Workspace unavailable", systemImage: "exclamationmark.triangle",
                    description: Text("Recover workspace.json in Application Support/Neural Harmonics/SwiftTerm and reopen SwiftTerm."))
            } else {
                branch(workspace.saved.layout.tree)
            }
        }
            .frame(minWidth: 580, minHeight: 380)
            .toolbar {
                ToolbarItemGroup {
                    Button("Pane Previews", systemImage: "rectangle.grid.2x2") { previews.toggle() }
                        .popover(isPresented: $previews) {
                            ScrollView {
                                LazyVGrid(columns: [GridItem(.fixed(210)), GridItem(.fixed(210))], spacing: 14) {
                                    ForEach(workspace.saved.layout.tree.terminals, id: \.self) { id in
                                        if let shell = workspace.saved.shells[id] {
                                            Button {
                                                previews = false
                                                workspace.saved.layout.focus = id
                                                if let view = workspace.runtimes[id]?.view { view.window?.makeFirstResponder(view) }
                                            } label: {
                                                VStack(alignment: .leading) {
                                                    if let record = shell.terminalRecord {
                                                        LivePanePreview(record: record, style: workspace.saved.style(id))
                                                            .frame(width: 210, height: 115).clipShape(RoundedRectangle(cornerRadius: 5))
                                                    } else {
                                                        Text("Stopped").frame(width: 210, height: 115)
                                                    }
                                                    Label(shell.title, systemImage: "terminal").lineLimit(1)
                                                }
                                            }.buttonStyle(.plain)
                                        }
                                    }
                                }.padding()
                            }.frame(width: 466, height: min(480, 180 * ceil(Double(workspace.saved.shells.count) / 2)))
                        }
                    Button("SSH", systemImage: "network") { workspace.showingSSH = true }
                    Button("Split Right", systemImage: "rectangle.split.2x1") { workspace.split(beside: workspace.saved.layout.focus, right: true) }
                    Button("Split Down", systemImage: "rectangle.split.1x2") { workspace.split(beside: workspace.saved.layout.focus, right: false) }
                    Button("Find", systemImage: "magnifyingglass") { workspace.active?.finder.open() }
                    Button("Terminal Agent", systemImage: "sparkles") { workspace.active?.toggleAgent() }
                }
            }
            .sheet(isPresented: $workspace.showingSSH) { SSHSheet().environmentObject(workspace) }
            .alert(item: $workspace.confirm) { action in
                let restart: Bool
                switch action { case .close: restart = false; case .restart: restart = true }
                return Alert(title: Text(restart ? "Restart this shell?" : "End this shell?"),
                    message: Text("Running work in this pane will end. Close the window to leave the shell running."),
                    primaryButton: .destructive(Text(restart ? "Restart" : "End Shell")) { workspace.execute(action) },
                    secondaryButton: .cancel())
            }
            .alert("Terminal", isPresented: Binding(get: { workspace.issue != nil }, set: { if !$0 { workspace.issue = nil } })) {
                Button("OK") { workspace.issue = nil }
            } message: { Text(workspace.issue ?? "") }
            .background(WindowSetup())
    }

    private func branch(_ tree: TerminalTree) -> AnyView {
        switch tree {
        case .pane(let id):
            guard let pane = workspace.runtimes[id], let shell = workspace.saved.shells[id] else { return AnyView(EmptyView()) }
            return AnyView(Pane(workspace: workspace, shell: shell, runtime: pane, link: pane.link)
                .environmentObject(providers).id(ObjectIdentifier(pane)))
        case .split(let id, let vertical, let fraction, let a, let b):
            return AnyView(NativeDivision(vertical: vertical, fraction: fraction, first: branch(a), second: branch(b)) {
                workspace.saved.layout.tree.divide(id, fraction: $0)
            }.id(id))
        }
    }
}

private struct WindowSetup: NSViewRepresentable {
    final class Anchor: NSView {
        private var monitor: Any?
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window else { return false }
            if let shell = window.firstResponder as? ShellView {
                return shell.handleAgentKey(event) || shell.handleShellKey(event)
            }
            if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
               let field = editor.delegate as? TerminalFind.Field, let owner = field.owner {
                let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
                if event.keyCode == 53, flags.isEmpty { owner.close(); return true }
                if [36, 76].contains(event.keyCode), flags.isEmpty || flags == .shift {
                    owner.navigate(previous: flags == .shift)
                    return true
                }
            }
            return false
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard let window else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
            guard window.frameAutosaveName.isEmpty else { return }
            let name = "SwiftTerm.workspace.v1"
            if !window.setFrameUsingName(name) { window.center() }
            window.setFrameAutosaveName(name)
        }
    }
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
}
