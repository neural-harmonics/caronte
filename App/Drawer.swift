import NHDrawer
import NHTerminalUI
import NHUI
import NHWindows
import SwiftUI
import TerminalKit

struct Drawer: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var service: NHDrawerService
    @EnvironmentObject var providers: Providers
    @AppStorage("drawerDisplay") private var display = ""
    @AppStorage("drawerPresentation") private var presentation = NHDrawerPresentation.center
    private var rows = NHDrawerRows()
    @AppStorage("drawerAboveApps") private var pinned = false
    @State private var pending: Workspace.TerminalRequest?
    @State private var failure: String?
    @State private var layoutOptions = false
    private var appearance = NHAppearanceSettings()

    private var group: NHDrawerTab? {
        service.state.selectedTab.isGroup ? service.state.selectedTab : nil
    }

    private var all: [NHDrawerResourceID] {
        workspace.saved.layouts.map(\.resource)
    }

    private func title(_ resource: NHDrawerResourceID) -> String {
        return workspace.saved.shells[resource.id]?.title ?? "Terminal"
    }

    @State private var filter = SessionFilter.all
    @State private var expanded: UUID?
    var results: [NHDrawerResourceID] {
        guard filter != .all else { return matches }
        return matches.filter { resource in
            guard let layout = workspace.saved.layout(for:resource.id) else { return false }
            return filter.includes(workspace.panes(layout),background:workspace.sessions.hidden.contains(layout.focus))
        }
    }

    private var matches: [NHDrawerResourceID] {
        let query = service.state.search
        if query.isEmpty { return group?.members ?? all }
        return all.compactMap { resource -> (NHDrawerResourceID, Int, String)? in
            let ids = workspace.saved.layout(for: resource.id)?.tree.terminals ?? []
            let names = service.state.tabs.filter { $0.members.contains(resource) }.map(\.title)
            let fields = ([workspace.saved.shells[resource.id]].compactMap { $0 } + ids.compactMap(workspace.saved.paneShell)).flatMap {
                [$0.title, $0.folder, $0.unavailableHost ?? $0.remote?.destination ?? "Local"]
            }
            let context = ids.flatMap { id in
                [workspace.saved.owner(of:id)?.state(id).displayName, workspace.sessions.values[id]?.process,
                 workspace.sessions.values[id]?.directory].compactMap { $0 }
            }
            let name = title(resource)
            guard
                let rank = NHDrawerSearch.rank(
                    query, title: name, metadata: (fields + names + context).joined(separator: " · "))
            else { return nil }
            return (resource, rank, name)
        }.sorted {
            $0.1 == $1.1 ? $0.2.localizedStandardCompare($1.2) == .orderedAscending : $0.1 < $1.1
        }.map { $0.0 }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }

    private func open(_ resource: NHDrawerResourceID) {
        perform { try workspace.open(resource) }
    }

    @ViewBuilder private func actions(_ resource: NHDrawerResourceID) -> some View {
        Button("Open") { open(resource) }
        if let shell = workspace.saved.shells[resource.id], resource.kind == "terminal" {
            Button("Edit Terminal…") { workspace.editTerminal(shell) }
            if let layout = workspace.saved.layout(for: shell.id), workspace.hasSessions(layout) {
                Button("Stop Terminal…", role: .destructive) {
                    perform { pending = try workspace.terminalRequest(.stop, for: shell) }
                }
            }
            Button("Delete Terminal…", role: .destructive) {
                perform { pending = try workspace.terminalRequest(.delete, for: shell) }
            }
        }
        if service.state.tabs.contains(where: { $0.id == .resource(resource) }) {
            Button("Remove from tab bar") { perform { try service.deleteTab(.resource(resource)) } }
        } else {
            Button("Add to tab bar") {
                perform {
                    try service.createTab(
                        title: title(resource), destination: .resource(resource), placement: .pinned)
                }
            }
        }
        ForEach(service.state.tabs.filter(\.isGroup)) { tab in
            if tab.members.contains(resource) {
                Button("Remove from " + tab.title) {
                    perform { try service.unlinkResource(resource, from: tab.id) }
                }
            } else {
                Button("Add to " + tab.title) { perform { try service.linkResource(resource, to: tab.id) } }
            }
        }
    }

    private func snapshot(_ tree: TerminalTree) -> AnyView {
        switch tree {
        case .pane(let id):
            if workspace.sessions.values[id]?.sensitive == true {
                return AnyView(Color.secondary.opacity(0.1).overlay(Image(systemName:"lock.shield")))
            }
            guard let record = workspace.saved.paneShell(id)?.sessionRecord else {
                return AnyView(Color.secondary.opacity(0.15).overlay(Image(systemName: "terminal")))
            }
            return AnyView(LivePanePreview(record: record, style: workspace.saved.style(id)))
        case .split(_, let vertical, let ratio, let first, let second):
            return AnyView(
                GeometryReader { geometry in
                    if vertical {
                        HStack(spacing: 1) {
                            snapshot(first).frame(width: max(0, geometry.size.width - 1) * ratio)
                            snapshot(second)
                        }
                    } else {
                        VStack(spacing: 1) {
                            snapshot(first).frame(height: max(0, geometry.size.height - 1) * ratio)
                            snapshot(second)
                        }
                    }
                })
        }
    }

    private func row(_ resource: NHDrawerResourceID) -> some View {
        let shell = resource.kind == "terminal" ? workspace.saved.shells[resource.id] : nil
        let layout = workspace.saved.layout(for: resource.id)
        let tree = layout?.tree
        let preview = tree.flatMap { tree -> AnyView? in
            guard tree.terminals.contains(where: { workspace.saved.paneShell($0)?.sessionRecord != nil })
            else {
                return AnyView(snapshot(tree))
            }
            return AnyView(NHHoverPreview { snapshot(tree) })
        }
        let panes = layout.map(workspace.panes) ?? []
        let inline = presentation == .center
        let current = panes.filter { $0.activity.live }
        return VStack(spacing:0) {
            NHDrawerItemRow(minimumLeading: 360, minimumStatus: 184, preview: preview) {
                Button {
                    open(resource)
                } label: {
                    let hosts =
                        tree?.terminals.compactMap(workspace.saved.paneShell).map {
                            $0.unavailableHost ?? $0.remote?.destination ?? "Local"
                        } ?? []
                    NHTerminalRowLabel(
                        title: title(resource), layout: shell == nil,
                        host: Set(hosts).sorted().joined(separator: " · "), folder: panes.priorityPane?.activity.directory ?? shell?.folder ?? "",
                        tint: nhTerminalTint(shell?.customColor, fallback: shell?.color ?? .mint),
                        search: service.state.search.isEmpty ? nil : (service.state.search, appearance.palette.accent),
                        sessionDetail: panes.count > 1 ? "\(panes.count) panes" : (current.first?.activity.process ?? "Terminal"))
                }.buttonStyle(.plain)
            } status: {
                if workspace.endingTerminals.contains(resource.id) {
                    Text("Stopping…")
                } else if !current.isEmpty && (panes.count > 1 || workspace.runtimes[resource.id]?.link.agent.activity == nil) {
                    NHSessionSummary(panes, expand:inline ? {
                        expanded = expanded == resource.id ? nil : resource.id
                    } : nil, focus:workspace.reveal)
                } else if let shell, let layout, layout.tree.terminals.count == 1, let runtime = workspace.runtimes[layout.focus] {
                    if panes.first?.activity.kind == .disconnected { Text("Disconnected") }
                    RuntimeStatus(shell: shell, runtime: runtime, running: workspace.hasSessions(layout)) {
                        workspace.startInBackground(shell)
                    }
                } else if let layout {
                    let ids = layout.tree.terminals
                    NHTerminalShelfStatus.layout(
                        running: ids.filter { workspace.saved.paneShell($0)?.sessionRecord != nil }.count, total: ids.count)
                }
            } actions: {
                let owner = layout?.id
                NHTerminalRowActions(
                    id: resource.id, title: title(resource),
                    detached: owner.flatMap { workspace.windows[$0] } != nil,
                    open: { open(resource) },
                    detach: {
                        perform { try workspace.detach(resource, providers: providers) }
                    },
                    dock: { perform { try workspace.dock(resource) } })
                Menu {
                    actions(resource)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).nhDrawerControl("More actions")
            }.contextMenu { actions(resource) }.draggable(service.dragToken(for: resource))
                .disabled(workspace.endingTerminals.contains(resource.id))
            if inline, expanded == resource.id, panes.count > 1 {
                Divider().padding(.horizontal,12)
                NHSessionPanes(panes,activate:workspace.reveal).padding(8)
                    .background(appearance.palette.surface,in:RoundedRectangle(cornerRadius:10))
            }
        }
    }

    private var shelf: some View {
        VStack {
            HStack {
                Text(group?.title ?? "Terminals").font(.headline).lineLimit(1)
                NHSessionFilter($filter)
                Spacer()
                TextField("Search", text: Binding(get: { service.state.search }, set: service.search))
                    .frame(
                        maxWidth: 220)
                if let group {
                    Menu("Add existing") {
                        ForEach(all.filter { !group.members.contains($0) }, id: \.self) { id in
                            Button(title(id)) { perform { try service.linkResource(id, to: group.id) } }
                        }
                    }.fixedSize()
                }
                Button("New Terminal", systemImage: "plus") { workspace.editTerminal() }
            }
            if results.isEmpty {
                ContentUnavailableView(
                    all.isEmpty ? "Create your first terminal" : "No terminals found", systemImage: "terminal"
                )
            } else {
                let compact = presentation == .compact
                if !compact { NHResourceHeader(sessions:true) }
                ScrollView {
                    NHDrawerGrid(compact: compact) {
                        ForEach(results, id: \.self) { row($0).nhCompactCardOutline(compact) }
                    }
                }
            }
        }.padding(12)
    }

    private var showingPane: Bool {
        !workspace.detached && workspace.saved.shelf != true && !workspace.saved.shells.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if showingPane { NHToolbarButton(title: "Back", symbol: "chevron.left", action: back) }
                Text("Caronte").font(.headline).lineLimit(1).allowsHitTesting(false)
                Spacer(minLength: 4)
                NHRowOptionsButton(scope: "Applies to all terminal groups")
                NHToolbarButton(title: "Workspace layout", symbol: "rectangle.split.3x1", selected: layoutOptions) {
                    layoutOptions.toggle()
                }
                .popover(isPresented: $layoutOptions, arrowEdge: .bottom) {
                    Picker("Layout", selection: $presentation) {
                        ForEach(NHDrawerPresentation.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.radioGroup).nhWindowFocus(neutral: true)
                    .padding(16)
                    .tint(appearance.palette.accent)
                    .environment(\.colorScheme, appearance.overrideScheme ?? appearance.systemScheme)
                }
                NHToolbarButton(
                    title: pinned ? "Unpin" : "Pin above other apps", symbol: pinned ? "pin.fill" : "pin",
                    selected: pinned
                ) { pinned.toggle() }
                NHToolbarButton(title: "Settings", symbol: "gearshape") { workspace.showSettings(providers) }
                NHToolbarButton(title: "Hide Drawer", symbol: "xmark") { workspace.controller.hide() }
            }.nhDragBar { workspace.controller.reset(presentation, expanded: showingPane) }
            NHDrawerView(service: service) {
                if showingPane {
                    WorkspaceView(workspace: workspace).id(workspace.drawerMount)
                } else {
                    shelf.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }.frame(minWidth: 620, minHeight: 420)
            .background(NHMaterialSurface(shape: Rectangle()))
            .ignoresSafeArea(.container, edges: .top)
            .background(
                DrawerAnchor(
                    controller: workspace.controller, pinned: pinned, presentation: presentation,
                    expanded: showingPane)
            )
            .nhWindowFocus()
            .onChange(of: showingPane) {
                workspace.controller.position(presentation, expanded: showingPane)
            }
            .onChange(of: presentation) { _, value in
                workspace.controller.position(value, expanded: showingPane)
            }
            .onChange(of: display) { workspace.controller.position(presentation, expanded: showingPane) }
            .onChange(of: service.state.selection) { _, tab in
                if case .resource(let id) = tab {
                    open(id)
                } else if let resource = service.state.current {
                    open(resource)
                } else {
                    workspace.saved.shelf = true
                }
            }
            .onExitCommand { if workspace.active?.finder.visible != true { back() } }
            .sheet(
                isPresented: Binding(get: { workspace.showingSSH }, set: { workspace.showingSSH = $0 })
            ) {
                SSHSheet().environmentObject(workspace).nhWindowFocus(neutral: true)
            }
            .alert(
                pending?.action == .stop ? "Stop terminal?" : "Delete saved terminal?",
                isPresented: Binding(
                    get: { pending != nil },
                    set: { if !$0 { pending = nil } }), presenting: pending
            ) { request in
                Button(request.action == .stop ? "Stop Terminal" : "Delete Terminal", role: .destructive) {
                    Task {
                        do { try await workspace.endTerminal(request) }
                        catch { failure = error.localizedDescription }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { request in
                let name = "“" + request.shell.title + "”"
                let count = request.sessions.count
                let warning = count == 1 ? "Running work in this pane will end." : "Running work in all \(count) panes will end."
                if request.action == .stop {
                    Text("Stop " + name + "? " + warning + " The terminal will stay in your library and groups.")
                } else {
                    Text("Remove " + name + " from the library, groups and tab bar?" + (count > 0 ? " " + warning : ""))
                }
            }
            .alert(
                "Caronte",
                isPresented: Binding(
                    get: { failure != nil || (!showingPane && workspace.issue != nil) },
                    set: {
                        if !$0 {
                            failure = nil
                            workspace.issue = nil
                        }
                    })
            ) {
                Button("OK") {
                    failure = nil
                    workspace.issue = nil
                }
            } message: {
                Text(failure ?? workspace.issue ?? "")
            }
    }

    private func back() {
        if showingPane {
            service.back()
            if let resource = service.state.current {
                open(resource)
            } else {
                workspace.saved.shelf = true
            }
        } else if !service.back() {
            workspace.controller.hide()
        }
    }
}

struct RuntimeStatus: View {
    let shell: Shell
    @ObservedObject var link: ShellConnection
    @ObservedObject var agent: TerminalAgent
    let running: Bool
    let runtime: PaneRuntime
    let start: () -> Void

    init(shell: Shell, runtime: PaneRuntime, running: Bool, start: @escaping () -> Void) {
        self.shell = shell
        self.link = runtime.link
        self.agent = runtime.link.agent
        self.running = running
        self.runtime = runtime
        self.start = start
    }

    var status: NHTerminalShelfStatus {
        if shell.unavailableHost != nil { return .shell("SSH unavailable") }
        if shell.remote != nil && link.readiness == .authentication { return .shell("Possible sign-in") }
        if let activity = agent.activity { return .agent(activity) }
        if !running && runtime.canStartInBackground {
            return .start(layout: false, action: start)
        }
        return .shell(link.status == "Starting" && runtime.task == nil ? "Running" : link.status)
    }

    var body: some View { status }
}

private struct DrawerAnchor: NSViewRepresentable {
    let controller: NHDrawerWindowController
    let pinned: Bool
    let presentation: NHDrawerPresentation
    let expanded: Bool
    @Environment(\.openWindow) private var openWindow
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.level = pinned ? .floating : .normal
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(button)?.isHidden = true
            }
            guard controller.window !== window else { return }
            let open = openWindow
            controller.reopen = { open(id: "workspace") }
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.minSize = NSSize(width: 620, height: 420)
            controller.attach(window, legacyFrame: "SwiftTerm.workspace.v1", expanded: expanded)
            controller.position(presentation, expanded: expanded)
        }
    }
}
