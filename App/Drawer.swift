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
    @Environment(\.openSettings) private var settings
    @AppStorage("drawerDisplay") private var display = ""
    @AppStorage("drawerPresentation") private var presentation = NHDrawerPresentation.center
    private var rows = NHDrawerRows()
    @AppStorage("drawerAboveApps") private var pinned = false
    @State private var deleting: Shell?
    @State private var failure: String?
    private var appearance = NHAppearanceSettings()

    private var group: NHDrawerTab? {
        service.state.selectedTab.isGroup ? service.state.selectedTab : nil
    }

    private var all: [NHDrawerResourceID] {
        workspace.saved.layouts.flatMap { layout in
            let panes = layout.tree.terminals.map { NHDrawerResourceID("terminal", $0) }
            return panes.count > 1 ? [NHDrawerResourceID("layout", layout.id)] + panes : panes
        }
    }

    private func title(_ resource: NHDrawerResourceID) -> String {
        if resource.kind == "layout" {
            return workspace.saved.layouts.first { $0.id == resource.id }?.name ?? "Layout"
        }
        return workspace.saved.shells[resource.id]?.title ?? "Terminal"
    }

    var results: [NHDrawerResourceID] {
        let query = service.state.search
        if query.isEmpty { return group?.members ?? all }
        return all.compactMap { resource -> (NHDrawerResourceID, Int, String)? in
            let ids =
                resource.kind == "layout"
                ? workspace.saved.layouts.first { $0.id == resource.id }?.tree.terminals ?? []
                : [resource.id]
            let names = service.state.tabs.filter { $0.members.contains(resource) }.map(\.title)
            let fields = ids.compactMap { workspace.saved.shells[$0] }.flatMap {
                [$0.title, $0.folder, $0.unavailableHost ?? $0.remote?.destination ?? "Local"]
            }
            let name = title(resource)
            guard
                let rank = NHDrawerSearch.rank(
                    query, title: name, metadata: (fields + names).joined(separator: " · "))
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
            Button("Delete Terminal…", role: .destructive) { deleting = shell }
                .disabled(
                    shell.terminalRecord != nil
                        || workspace.saved.owner(of: shell.id).map { workspace.windows[$0.id] != nil } == true)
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
            guard let record = workspace.saved.shells[id]?.terminalRecord else {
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
        let layout = workspace.saved.layouts.first { $0.id == resource.id }
        let tree = shell.map { TerminalTree.pane($0.id) } ?? layout?.tree
        let preview = tree.flatMap { tree -> AnyView? in
            guard tree.terminals.contains(where: { workspace.saved.shells[$0]?.terminalRecord != nil })
            else {
                return AnyView(snapshot(tree))
            }
            return AnyView(NHHoverPreview { snapshot(tree) })
        }
        return NHDrawerItemRow(minimumLeading: 360, preview: preview) {
            Button {
                open(resource)
            } label: {
                let hosts =
                    tree?.terminals.compactMap { workspace.saved.shells[$0] }.map {
                        $0.unavailableHost ?? $0.remote?.destination ?? "Local"
                    } ?? []
                NHTerminalRowLabel(
                    title: title(resource), layout: shell == nil,
                    host: Set(hosts).sorted().joined(separator: " · "), folder: shell?.folder ?? "",
                    tint: nhTerminalTint(shell?.customColor, fallback: shell?.color ?? .mint),
                    search: service.state.search.isEmpty ? nil : (service.state.search, appearance.palette.accent))
            }.buttonStyle(.plain)
        } status: {
            if let shell, let runtime = workspace.runtimes[shell.id] {
                if shell.unavailableHost != nil {
                    Text("SSH unavailable")
                } else {
                    RuntimeStatus(
                        link: runtime.link, running: shell.terminalRecord != nil,
                        start: shell.remote == nil ? { workspace.startInBackground(shell) } : nil)
                }
            } else if let layout {
                let ids = layout.tree.terminals
                NHTerminalShelfStatus.layout(
                    running: ids.filter { workspace.saved.shells[$0]?.terminalRecord != nil }.count, total: ids.count)
            }
        } actions: {
            let owner = layout?.id ?? workspace.saved.owner(of: resource.id)?.id
            NHTerminalRowActions(
                id: resource.id, title: title(resource),
                detached: owner.flatMap { workspace.windows[$0] } != nil,
                open: { open(resource) },
                detach: {
                    perform {
                        try workspace.open(resource)
                        workspace.detach(providers)
                    }
                },
                dock: { perform { try workspace.dock(resource) } })
            Menu {
                actions(resource)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).nhDrawerControl("More actions")
        }.contextMenu { actions(resource) }.draggable(service.dragToken(for: resource))
    }

    private var shelf: some View {
        VStack {
            HStack {
                Text(group?.title ?? "Terminals").font(.headline)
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
                NHResourceHeader()
                ScrollView { LazyVStack(spacing: rows.gap) { ForEach(results, id: \.self) { row($0) } } }
            }
        }.padding(12)
    }

    private var showingPane: Bool {
        !workspace.detached && workspace.saved.shelf != true && !workspace.saved.shells.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if showingPane { NHToolbarButton(title: "Back", symbol: "chevron.left", action: back) }
                Text("Caronte").font(.headline).lineLimit(1).allowsHitTesting(false)
                Spacer(minLength: 4)
                if showingPane {
                    NHToolbarButton(title: "Detach", symbol: "arrow.up.right.square") { workspace.detach(providers) }
                }
                ViewThatFits(in: .horizontal) {
                    HStack {
                        NHRowOptionsButton(scope: "Applies to all terminal groups")
                        Picker("Layout", selection: $presentation) {
                            ForEach(NHDrawerPresentation.allCases, id: \.self) { Text($0.rawValue) }
                        }.fixedSize()
                    }
                    Menu {
                        Picker("Layout", selection: $presentation) {
                            ForEach(NHDrawerPresentation.allCases, id: \.self) { Text($0.rawValue) }
                        }
                        Toggle("Live previews", isOn: rows.$previews)
                        Button("Row settings…") { settings() }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .fixedSize().accessibilityLabel("Drawer options")
                }
                NHToolbarButton(
                    title: pinned ? "Unpin" : "Pin above other apps", symbol: pinned ? "pin.fill" : "pin",
                    selected: pinned
                ) { pinned.toggle() }
                NHToolbarButton(title: "Settings", symbol: "gear") { settings() }
                NHToolbarButton(title: "Hide Drawer", symbol: "xmark") { workspace.controller.hide() }
            }.nhDragBar { workspace.controller.reset(presentation, expanded: showingPane) }
            NHDrawerView(service: service) {
                if showingPane {
                    WorkspaceView(workspace: workspace).id(workspace.drawerMount)
                } else {
                    shelf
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
                SSHSheet().environmentObject(workspace)
            }
            .alert(
                "Delete saved terminal?",
                isPresented: Binding(
                    get: { deleting != nil },
                    set: { if !$0 { deleting = nil } }), presenting: deleting
            ) { shell in
                Button("Delete", role: .destructive) { perform { try workspace.delete(shell) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Remove " + $0.title + " from the library and all groups?")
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

private struct RuntimeStatus: View {
    @ObservedObject var link: ShellConnection
    @ObservedObject var agent: TerminalAgent
    let running: Bool

    let start: (() -> Void)?
    init(link: ShellConnection, running: Bool, start: (() -> Void)?) {
        self.start = start
        self.link = link
        self.agent = link.agent
        self.running = running
    }
    var body: some View {
        if let activity = agent.activity {
            NHTerminalShelfStatus.agent(activity)
        } else if let start, !running, link.status == "Starting" || link.status.hasPrefix("Finished") {
            NHTerminalShelfStatus.start(layout: false, action: start)
        } else {
            NHTerminalShelfStatus.shell(link.status == "Starting" ? (running ? "Running" : "Stopped") : link.status)
        }
    }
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
            guard controller.window !== window else { return }
            let open = openWindow
            controller.reopen = { open(id: "workspace") }
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(button)?.isHidden = true
            }
            window.minSize = NSSize(width: 620, height: 420)
            controller.attach(window, legacyFrame: "SwiftTerm.workspace.v1", expanded: expanded)
            controller.position(presentation, expanded: expanded)
        }
    }
}
