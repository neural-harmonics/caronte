import NHTerminalUI
import NHUI
import NHWindows
import SwiftUI
import TerminalKit

extension ShellView: NHConsumesTab {}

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
    @AppStorage("appearance") private var mode = "System"
    @AppStorage("terminalBlocks") private var blocks = false
    @AppStorage("cacheCommandOutput") private var cacheOutput = false

    private var agentStyle: TerminalAgentStyle {
        NHTerminalAgentPresentation.style(palette: appearance.palette)
    }

    var body: some View {
        GeometryReader { bounds in
            VStack(spacing: 0) {
                if (owner?.tree.terminals.count ?? 0) > 1 && !maximized {
                    // Native split views host each caption in its own SwiftUI environment.
                    PaneToolbar(workspace: workspace, shell: shell, runtime: runtime, link: link,
                        placement: .caption(width: bounds.size.width))
                        .padding(.horizontal, 6)
                        #if DEBUG
                            .background(NHActionMarker(identifier: "pane-caption-" + id.uuidString))
                        #endif
                        .environment(\.nhDragBarStyle, .mini)
                        .nhBarSurface()
                        .environment(\.colorScheme, mode == "System" ? appearance.systemScheme : mode == "Light" ? .light : .dark)
                        .contentShape(Rectangle()).onTapGesture { focus() }
                }
                if !link.issue.isEmpty {
                    Text(link.issue).font(.caption).foregroundStyle(.red).textSelection(.enabled).padding(6)
                }
                TerminalAgentDock(link: link, saved: Binding(
                    get: { owner?.state(id).agentLayout },
                    set: { next in workspace.updatePane(id) { $0.agentLayout = next } }
                )) {
                    if link.status.hasPrefix("Finished") || link.status == "Disconnected" || link.status == "Error" {
                        ContentUnavailableView {
                            Label(link.status, systemImage: "terminal")
                        } actions: {
                            Button(link.status.hasPrefix("Finished") ? "Open Shell" : "Reconnect") { workspace.replace(id) }
                        }
                    } else {
                        surface
                    }
                } panel: { placement in
                    TerminalAgentBar(
                        link: link, maximum: max(130, bounds.size.height - 95),
                        runsStartupCommand: shell.startupCommand != nil, style: agentStyle, placement: placement,
                        path: { providers.paths[$0] },
                        options: { AnyView(AgentOptions(agent: link.agent).environmentObject(providers)) },
                        restart: { offer in Task { await link.restart(shell, agentOffer: offer) } }
                    ).panel
                }
            }
        }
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
        .inlineCommandHistory(link: link, style: style,
            enabled: shell.tracksCommands && link.shellIntegrationEnabled != false && (style.profile.blocks ?? blocks),
            cacheLargeResults: cacheOutput, focus: focus)
        .overlay { TerminalFindBar(find: link.finder) }
    }
}

/// Single panes share the window toolbar. Split captions own their pane-specific menus.
struct PaneToolbar: View {
    enum Placement: Equatable { case embedded, detached, caption(width: CGFloat) }

    @EnvironmentObject var providers: Providers
    @ObservedObject var workspace: Workspace
    let shell: Shell
    let runtime: PaneRuntime
    @ObservedObject var link: ShellConnection
    let placement: Placement
    private var appearance = NHAppearanceSettings()

    private var id: UUID { shell.id }
    private var owner: TerminalLayout? { workspace.saved.owner(of: id) }
    private var maximized: Bool { owner.flatMap { workspace.maximized[$0.id] } == id }
    private var style: PaneStyle { workspace.saved.style(id) }
    private var host: String { shell.remote?.destination ?? shell.unavailableHost ?? "Local" }
    private var directory: String {
        let path = link.activity.directory ?? shell.folder
        return shell.remote == nil ? (path as NSString).abbreviatingWithTildeInPath : path
    }

    var body: some View {
        if case .caption(let width) = placement {
            HStack(spacing: 4) {
                if width >= 110 { location(compact: width < 200) }
                else { Spacer(minLength: 0) }
                TerminalAgentBadge(link: link, compact: width < 360)
                if width >= 84 { profile }
                actions(includeProfile: width < 84)
            }
            .frame(height: 26)
            .overlay(alignment: .bottom) {
                if owner?.focus == id {
                    Rectangle().fill(appearance.palette.accent).frame(height: 2).allowsHitTesting(false)
                }
            }
        } else {
            let split = (owner?.tree.terminals.count ?? 0) > 1 && !maximized
            if split {
                Text(owner?.name ?? shell.title).font(.headline).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading).allowsHitTesting(false)
            } else {
                location(compact: false)
            }
            if placement == .embedded || split {
                NHToolbarButton(title: "Open SSH Shell", symbol: "network", action: openSSH)
            }
            NHToolbarButton(title: "Split Right", symbol: "rectangle.split.2x1") {
                workspace.split(beside: id, right: true)
            }
            NHToolbarButton(title: "Split Down", symbol: "rectangle.split.1x2") {
                workspace.split(beside: id, right: false)
            }
            NHToolbarButton(title: "Find in this pane", symbol: "magnifyingglass") { link.finder.open() }
            if !split { TerminalAgentBadge(link: link) }
            NHToolbarButton(title: "Toggle Terminal Agent", symbol: "sparkles", selected: link.showAgent) {
                link.toggleAgent()
            }
            if !split {
                NHToolbarDivider()
                profile
                actions()
            }
        }
    }

    private func openSSH() {
        workspace.controller.show(focusingContent: true)
        workspace.showingSSH = true
    }

    private func location(compact: Bool) -> some View {
        let name = placement == .detached ? owner?.name ?? shell.title : host
        return HStack(spacing: 6) {
            if placement == .embedded {
                Image(systemName: shell.remote == nil ? "terminal" : "network")
            } else {
                Circle().fill(link.status == "Running" ? Color.green : .orange).frame(width: 8, height: 8)
            }
            Text(owner?.state(id).displayName ?? name).fontWeight(.semibold).truncationMode(.middle)
            if !compact {
                Text(directory).truncationMode(.head)
                    .foregroundStyle(placement == .detached ? Color.secondary : appearance.palette.accent)
            }
            if let activity = workspace.sessions.activity(for:id), activity.live {
                NHSessionStatus(activity, compact:compact).fixedSize()
            } else if link.status != "Running" {
                Text(link.status).foregroundStyle(.secondary).truncationMode(.tail)
            }
        }
        .font(.callout).lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help([host, directory, link.status].joined(separator: " · "))
        .allowsHitTesting(placement != .detached)
    }

    private var profile: some View {
        NHPaneProfileMenu(
            profiles: workspace.saved.profiles, current: style.profile,
            explicit: owner?.state(id).profile,
            select: { profile in workspace.updatePane(id) { $0.profile = profile } },
            edit: {
                workspace.showSettings(providers, page: .profiles, profile: style.profile.id)
            },
            manage: { workspace.showSettings(providers, page: .profiles) }
        )
        .fixedSize()
    }

    private func actions(includeProfile: Bool = false) -> some View {
        Menu {
            if placement == .detached { Button("Open SSH Shell", action: openSSH) }
            if includeProfile { profile }
            Button("Rename Pane…") {
                NHSessionDialog.rename(owner?.state(id).displayName) { value in
                    workspace.updatePane(id) { $0.displayName = value }
                }
            }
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
            NHToolbarIcon("ellipsis")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Pane actions").help("Pane actions")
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
        editTerminal(shell, pane: id)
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
        command("Close Pane", key: "w", shift: true) { self.closePane(id) }
        return menu
    }
}
