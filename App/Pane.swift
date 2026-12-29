import NHTerminalUI
import NHUI
import NHWindows
import SwiftUI
import TerminalKit

struct Pane: View {
    @EnvironmentObject var providers: Providers
    @ObservedObject var workspace: Workspace
    let shell: Shell
    let runtime: PaneRuntime
    @ObservedObject var link: ShellConnection
    private var id: UUID { shell.id }
    private var owner: TerminalLayout? { workspace.saved.owner(of: id) }
    private var selected: Bool { owner?.focus == id }
    private var maximized: Bool { owner.flatMap { workspace.maximized[$0.id] } == id }
    private var style: PaneStyle { workspace.saved.style(id) }

    private var appearance = NHAppearanceSettings()
    @AppStorage("terminalBlocks") private var blocks = false

    private var agentStyle: TerminalAgentStyle {
        NHTerminalAgentPresentation.style(palette: appearance.palette)
    }

    var body: some View {
        GeometryReader { bounds in
            VStack(spacing: 0) {
                header
                if !link.issue.isEmpty {
                    Text(link.issue).font(.caption).foregroundStyle(.red).textSelection(.enabled).padding(6)
                }
                if link.status.hasPrefix("Finished") || link.status == "Disconnected" || link.status == "Error" {
                    ContentUnavailableView {
                        Label(link.status, systemImage: "terminal")
                    } actions: {
                        Button(link.status.hasPrefix("Finished") ? "Open Shell" : "Reconnect") { workspace.replace(id) }
                    }
                } else {
                    surface
                }
                if (style.profile.blocks ?? blocks) && !link.recent.isEmpty {
                    NHCommandBlockList(recent: link.recent, expanded: $link.expandedBlocks, link: link)
                }
                if link.showAgent {
                    TerminalAgentBar(
                        link: link, maximum: max(130, bounds.size.height - 95),
                        runsStartupCommand: shell.startupCommand != nil, style: agentStyle,
                        path: { providers.paths[$0] },
                        options: { AnyView(AgentOptions(agent: link.agent).environmentObject(providers)) },
                        restart: { offer in Task { await link.restart(shell, agentOffer: offer) } }
                    ).panel
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: shell.remote == nil ? "terminal" : "network")
                .help(shell.remote?.destination ?? "Local terminal")
            Text(link.activity.directory ?? shell.folder).lineLimit(1).truncationMode(.head)
            Spacer(minLength: 2)
            if link.status != "Running" { Text(link.status).foregroundStyle(.secondary) }
            NHPaneProfileMenu(
                profiles: workspace.saved.profiles, current: style.profile,
                explicit: owner?.state(id).profile,
                select: { profile in workspace.updatePane(id) { $0.profile = profile } },
                edit: {
                    workspace.showSettings(providers, page: .profiles, profile: style.profile.id)
                },
                manage: { workspace.showSettings(providers, page: .profiles) }
            )
            Menu {
                ForEach([true, false], id: \.self) { right in
                    NHPaneSplitMenu(
                        right: right, profiles: workspace.saved.profiles,
                        split: { profile in
                            workspace.split(beside: id, right: right, profile: profile)
                        }
                    ) { EmptyView() }
                }
                Divider()
                Button("Terminal Agent") { link.toggleAgent() }
                Button("Explain Screen") { link.explain(nil) }
                Button("Explain Last Command") { link.explain(link.recent.last) }.disabled(link.recent.isEmpty)
                Button("Explain Selection") {
                    guard let selection = runtime.view?.getSelection(), !selection.isEmpty else {
                        workspace.issue = "Select some terminal text first."
                        return
                    }
                    link.explain(nil, selection: selection)
                }
                Divider()
                Button("Restart Shell…") { workspace.request(.restart, for: id) }.disabled(!link.hasControl)
                Button(maximized ? "Restore Pane" : "Maximize Pane") {
                    workspace.toggleMaximize(id)
                }.disabled(owner?.tree.terminals.count == 1)
                Button("Close Pane", role: .destructive) { workspace.closePane(id) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: appearance.dragBar == .mini ? 12 : 14, weight: .medium))
                    .frame(width: 32, height: 26)
                    .contentShape(Rectangle())
            }.menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Pane actions").help("Pane actions")
            NHToolbarButton(title: "Close Pane", symbol: "rectangle.badge.xmark") { workspace.closePane(id) }
        }
        .font(.callout).menuStyle(.borderlessButton).padding(.horizontal, 10)
        .modifier(NHBarHeight(embedded: true))
        .background(NHMaterialSurface(shape: Rectangle()))
        .overlay {
            if selected && !maximized && (owner?.tree.terminals.count ?? 0) > 1 {
                Rectangle().fill(.primary.opacity(0.08)).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle()).onTapGesture { focus() }
    }

    private func focus() {
        workspace.focusPane(id)
        if let view = runtime.view { view.window?.makeFirstResponder(view) }
    }

    private var surface: some View {
        let id = shell.id
        let providers = providers
        return ShellSurface(
            link: link, points: style.profile.points,
            zoom: { [weak workspace] delta in
                guard let workspace else { return }
                workspace.updatePane(id) { state in
                    state.zoom = delta == 0 ? 0 : min(40, max(-40, state.zoom + delta))
                }
            }, close: { [weak workspace] in workspace?.closePane(id) },
            attached: { [weak workspace, weak runtime] view in
                DispatchQueue.main.async { [weak view] in
                    guard let runtime, let view else { return }
                    workspace?.mount(id, runtime, view: view)
                }
            }, wantsFocus: selected,
            focused: { [weak workspace] in
                workspace?.focusPane(id)
            },
            paneAction: { [weak workspace, weak link] action in
                switch action {
                case .split(let right): workspace?.split(beside: id, right: right)
                case .closeSplit: workspace?.closePane(id)
                case .focus(let key): workspace?.focus(id, arrow: key)
                case .agent: link?.toggleAgent()
                case .settings: workspace?.editOwner(of: id)
                case .saveLayout: break
                }
            },
            paneMenu: { [weak workspace] view in
                workspace?.paneMenu(id, view: view, providers: providers)
            }, runtime: runtime, style: style
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay { TerminalFindBar(find: link.finder) }
    }
}

@MainActor private final class PaneMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, key: String = "", shift: Bool = false, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(invoke), keyEquivalent: key)
        keyEquivalentModifierMask = shift ? [.command, .shift] : .command
        target = self
    }

    required init(coder: NSCoder) { fatalError("Menus are created programmatically") }
    @objc private func invoke() { run() }
}

extension Workspace {
    func editOwner(of id: UUID) {
        guard let owner = saved.owner(of: id), let shell = saved.shells[owner.terminalID] else { return }
        editTerminal(shell)
    }

    // Resolve at click time. The keyboard focus may still be in another pane.
    func paneMenu(_ id: UUID, view: ShellView, providers: Providers) -> NSMenu? {
        guard let owner = saved.owner(of: id), let runtime = runtimes[id], runtime.view === view else { return nil }
        let link = runtime.link
        let menu = NSMenu()
        menu.autoenablesItems = false

        @discardableResult func command(_ title: String, key: String = "", shift: Bool = false,
            in parent: NSMenu? = nil, _ run: @escaping () -> Void) -> NSMenuItem {
            let item = PaneMenuItem(title, key: key, shift: shift) {
                guard self.runtimes[id] === runtime else { return }
                run()
            }
            (parent ?? menu).addItem(item)
            return item
        }

        func submenu(_ title: String, in parent: NSMenu) -> NSMenu {
            let child = NSMenu(title: title)
            child.autoenablesItems = false
            parent.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = child
            return child
        }

        let selection = view.getSelection().flatMap { $0.isEmpty ? nil : $0 }
        command("Copy", key: "c") { view.copy(view) }.isEnabled = selection != nil
        command("Paste", key: "v") { view.paste(view) }
        command("Select All", key: "a") { view.selectAll(view) }
        command("Find…", key: "f") {
            self.focusPane(id)
            view.findText()
        }
        menu.addItem(.separator())
        let explain = command(selection == nil ? "Explain Screen" : "Explain Selection") {
            self.focusPane(id)
            link.explain(nil, selection: selection)
        }
        explain.isEnabled = !link.agent.running && !link.agent.paused && link.agent.restartOffer == nil
        command("Terminal Agent", key: "i") {
            self.focusPane(id)
            link.toggleAgent()
        }
        menu.addItem(.separator())
        let split = submenu("Split Pane", in: menu)
        for right in [true, false] {
            let direction = right ? "Split Right" : "Split Down"
            command(direction, key: "d", shift: !right, in: split) { self.split(beside: id, right: right) }
            let choices = submenu(direction + " with Profile", in: split)
            for profile in saved.profiles {
                command(profile.name, in: choices) { self.split(beside: id, right: right, profile: profile.id) }
            }
        }
        command(maximized[owner.id] == nil ? "Maximize Pane" : "Restore Pane") {
            self.toggleMaximize(id)
        }.isEnabled = owner.tree.terminals.count > 1
        menu.addItem(.separator())
        let profiles = submenu("Profile", in: menu)
        let explicit = owner.state(id).profile
        command("Use Terminal Default", in: profiles) {
            self.updatePane(id) { $0.profile = nil }
        }.state = explicit == nil ? .on : .off
        profiles.addItem(.separator())
        for profile in saved.profiles {
            command(profile.name, in: profiles) {
                self.updatePane(id) { $0.profile = profile.id }
            }.state = explicit == profile.id ? .on : .off
        }
        profiles.addItem(.separator())
        command("Edit Current Profile…", in: profiles) {
            self.showSettings(providers, page: .profiles, profile: self.saved.style(id).profile.id)
        }
        command("Manage Profiles…", in: profiles) { self.showSettings(providers, page: .profiles) }
        command("Terminal Settings…") { self.editOwner(of: id) }
        menu.addItem(.separator())
        command("Close Pane", key: "w") { self.closePane(id) }
        return menu
    }
}
