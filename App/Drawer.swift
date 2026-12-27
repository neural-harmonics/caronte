import NHDrawer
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

    private var results: [NHDrawerResourceID] {
        let query = service.state.search
        if query.isEmpty { return group?.members ?? all }
        return all.filter { resource in
            let shell = workspace.saved.shells[resource.id]
            let names = service.state.tabs.filter { $0.members.contains(resource) }.map(\.title)
            let fields = [title(resource), shell?.folder ?? "", shell?.remote?.destination ?? ""] + names
            return fields.contains { $0.localizedCaseInsensitiveContains(query) }
        }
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
            Button("Edit Terminal…") { workspace.editor = shell }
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
                    try service.createTab(title: title(resource), destination: .resource(resource), placement: .pinned)
                }
            }
        }
        ForEach(service.state.tabs.filter(\.isGroup)) { tab in
            if tab.members.contains(resource) {
                Button("Remove from " + tab.title) { perform { try service.unlinkResource(resource, from: tab.id) } }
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
            guard tree.terminals.contains(where: { workspace.saved.shells[$0]?.terminalRecord != nil }) else {
                return nil
            }
            return AnyView(NHHoverPreview { snapshot(tree) })
        }
        return NHDrawerItemRow(minimumLeading: 360, preview: preview) {
            Button {
                open(resource)
            } label: {
                HStack {
                    Image(systemName: shell == nil ? "rectangle.split.2x2" : "terminal.fill")
                        .foregroundStyle(nhTerminalTint(shell?.customColor, fallback: shell?.color ?? .blue))
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title(resource)).font(.headline).lineLimit(1)
                        if !rows.singleLine {
                            Text(shell == nil ? "Terminal layout" : "Terminal").font(.caption).foregroundStyle(
                                .secondary)
                        }
                    }
                    Spacer()
                    Text(
                        shell.map { ($0.unavailableHost ?? $0.remote?.destination ?? "Local") + " · " + $0.folder }
                            ?? "\(layout?.tree.terminals.count ?? 0) panes"
                    )
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        } status: {
            if let shell, let runtime = workspace.runtimes[shell.id] {
                if shell.unavailableHost != nil {
                    Text("SSH unavailable")
                } else {
                    RuntimeStatus(link: runtime.link, running: shell.terminalRecord != nil)
                }
            } else if let layout {
                let ids = layout.tree.terminals
                Text("\(ids.filter { workspace.saved.shells[$0]?.terminalRecord != nil }.count)/\(ids.count) running")
            }
        } actions: {
            Button("Open", systemImage: "arrow.right.circle") { open(resource) }.labelStyle(.iconOnly)
            Button("Detach", systemImage: "arrow.up.right.square") {
                perform {
                    try workspace.open(resource)
                    workspace.detach(providers)
                }
            }.labelStyle(.iconOnly).disabled(
                workspace.windows[layout?.id ?? workspace.saved.owner(of: resource.id)?.id ?? resource.id] != nil)
            Menu {
                actions(resource)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("More actions")
        }.contextMenu { actions(resource) }.draggable(service.dragToken(for: resource))
    }

    private var shelf: some View {
        VStack {
            HStack {
                Text(group?.title ?? "Terminals").font(.headline)
                Spacer()
                TextField("Search", text: Binding(get: { service.state.search }, set: service.search)).frame(
                    maxWidth: 220)
                if let group {
                    Menu("Add existing") {
                        ForEach(all.filter { !group.members.contains($0) }, id: \.self) { id in
                            Button(title(id)) { perform { try service.linkResource(id, to: group.id) } }
                        }
                    }.fixedSize()
                }
                Button("New Terminal", systemImage: "plus") { workspace.editor = Shell() }
            }
            if results.isEmpty {
                ContentUnavailableView(
                    all.isEmpty ? "Create your first terminal" : "No terminals found", systemImage: "terminal")
            } else {
                ScrollView { LazyVStack { ForEach(results, id: \.self) { row($0) } } }
            }
        }.padding(12)
    }

    private var showingPane: Bool {
        !workspace.detached && workspace.saved.shelf != true && !workspace.saved.shells.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if showingPane { Button("Back", systemImage: "chevron.left") { back() } }
                Text("Caronte").font(.headline).allowsHitTesting(false)
                Spacer()
                if showingPane {
                    Button("Detach", systemImage: "arrow.up.right.square") { workspace.detach(providers) }
                }
                Picker("Layout", selection: $presentation) {
                    ForEach(NHDrawerPresentation.allCases, id: \.self) { Text($0.rawValue) }
                }.fixedSize()
                NHToolbarButton(
                    title: pinned ? "Unpin" : "Pin above other apps", symbol: pinned ? "pin.fill" : "pin",
                    selected: pinned
                ) { pinned.toggle() }
                NHToolbarButton(title: "Settings", symbol: "gear") { settings() }
                NHToolbarButton(title: "Hide Drawer", symbol: "xmark") { workspace.controller.hide() }
            }.padding(.horizontal, 12).modifier(NHBarHeight()).background(
                NHWindowDragRegion { workspace.controller.position(presentation, expanded: showingPane) })
            NHDrawerView(service: service) {
                if showingPane { WorkspaceView(workspace: workspace).id(workspace.drawerMount) } else { shelf }
            }
        }.frame(minWidth: 620, minHeight: 420)
            .background(NHMaterialSurface(shape: Rectangle()))
            .background(DrawerAnchor(controller: workspace.controller, pinned: pinned))
            .onChange(of: presentation) { _, value in workspace.controller.position(value, expanded: showingPane) }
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
            .sheet(item: $workspace.editor) { shell in TerminalEditor(workspace: workspace, initial: shell) }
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
            if let resource = service.state.current { open(resource) } else { workspace.saved.shelf = true }
        } else if !service.back() {
            workspace.controller.hide()
        }
    }
}

private struct RuntimeStatus: View {
    @ObservedObject var link: ShellConnection
    @ObservedObject var agent: TerminalAgent
    let running: Bool

    init(link: ShellConnection, running: Bool) {
        self.link = link
        self.agent = link.agent
        self.running = running
    }
    var body: some View {
        if agent.proposal != nil {
            NHStatusLabel(title: "Approval required", tint: .orange)
        } else if agent.running {
            NHStatusLabel(title: "Working…", tint: .accentColor, active: true)
        } else {
            Text(link.status == "Starting" ? (running ? "Running" : "Stopped") : link.status).font(.caption)
        }
    }
}

private struct DrawerAnchor: NSViewRepresentable {
    let controller: NHDrawerWindowController
    let pinned: Bool
    @Environment(\.openWindow) private var openWindow
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.level = pinned ? .floating : .normal
            guard controller.window !== window else { return }
            let open = openWindow
            controller.reopen = { open(id: "workspace") }
            controller.attach(window)
            window.titleVisibility = .hidden
            let key = "SwiftTerm.workspace.v1"
            if !window.setFrameUsingName(key) { window.center() }
            window.setFrameAutosaveName(key)
        }
    }
}
