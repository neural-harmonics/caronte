import NHDrawer
import NHTerminalUI
import NHUI
import SwiftUI
import TerminalKit
import UserNotifications

/// Decodes just the identity and destination of a previous helper-backed host.
/// Legacy credentials and installation metadata are never used by Caronte.
struct SSHHost: Identifiable, Codable, Equatable {
    let id: String
    let destination: String
    var valid: Bool { !id.isEmpty && DirectSSH(destination: destination).validDestination }

    init(_ name: String) throws {
        id = UUID().uuidString
        destination = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard valid else { throw RemoteFailure("Enter an SSH alias or user@hostname.") }
    }
}

struct Shell: Codable, Identifiable, Equatable, NHTerminalOverrides {
    var color: NHResourceColor?
    var customColor: String?
    var themeOverride: String?
    var familyOverride: String?
    var pointsOverride: Int?
    var shapeOverride: TerminalProfile.Shape?
    var blinkOverride: Bool?
    var scrollbackOverride: Int?
    var blocksOverride: Bool?
    var name: String?
    var defaultProfile: UUID?
    var id = UUID()
    var remote: SSHHost?
    var unavailableHost: String?
    var folder = NSHomeDirectory()
    var executable = getpwuid(getuid()).map { String(cString: $0.pointee.pw_shell) } ?? "/bin/zsh"
    var integration: Bool? =
        UserDefaults.standard.object(forKey: "terminalDefaultIntegration") as? Bool ?? true
    var notifications: Bool? = UserDefaults.standard.bool(forKey: "terminalDefaultNotifications")
    var startupCommand: String?
    var bookmark: Data?
    var title: String {
        name ?? unavailableHost ?? remote?.destination ?? (executable as NSString).lastPathComponent
    }
}

extension Shell: ShellConfiguration {
    var launchLocation: NHTerminalLocation {
        NHTerminalLocation(host: remote?.id, folder: folder, shell: executable)
    }

    var recordDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Neural Harmonics/SwiftTerm/Sessions")
    }
    var remoteHost: RemoteHost? { nil }
    var directSSH: DirectSSH? {
        remote.map { DirectSSH(destination: $0.destination, directory: folder, shell: executable) }
    }
    func didObserve(_ id: UUID, _ activity: ShellActivity) {
        guard !NSApp.isActive, notifications == true, let command = activity.id,
            let exit = activity.code,
            (activity.elapsed ?? 0) > 10, Bundle.main.bundleIdentifier == "org.neuralharmonics.SwiftTerm"
        else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "Background command finished with exit code \(exit)."
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: command.uuidString, content: content, trigger: nil))
    }

    func validateDirectory() async throws -> String {
        guard unavailableHost == nil else {
            throw RemoteFailure("Reconnect this SSH host in Settings.")
        }
        if let directSSH {
            _ = try directSSH.arguments(command: startupCommand)
            return NSHomeDirectory()
        } else {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory),
                isDirectory.boolValue
            else {
                throw RemoteFailure("The starting directory is unavailable.")
            }
        }
        return folder
    }
}

struct SavedWorkspace: Codable {
    var hosts: [SSHHost]?
    var availableHosts: [SSHHost] {
        var seen = Set<String>()
        return ((hosts ?? []) + shells.values.compactMap(\.remote))
            .filter { seen.insert($0.id).inserted }.sorted { $0.destination < $1.destination }
    }
    var others: [TerminalLayout]?
    var shelf: Bool?
    var layouts: [TerminalLayout] { shells.isEmpty ? [] : [layout] + (others ?? []) }
    var layout: TerminalLayout
    var shells: [UUID: Shell]
    var profiles = [
        TerminalProfile(name: "Development"),
        TerminalProfile(name: "Monitoring", points: 12, theme: "Evergreen", shape: .bar),
        TerminalProfile(name: "Paper", theme: "Paper", blink: false),
    ]
    var catalog: ThemeCatalog?
    var imported: [ShellPalette] = []
    var palettes: [ShellPalette] { [.midnight, .evergreen, .paper] + imported }
    init() {
        let first = Shell()
        shells = [first.id: first]
        layout = TerminalLayout(name: "Terminal", tree: .pane(first.id), focus: first.id)
    }

    var valid: Bool {
        if let catalog {
            guard (try? ThemeCollection.address(catalog.source.repository)) != nil,
                !catalog.entries.isEmpty, catalog.entries.count <= 10_000,
                catalog.entries.allSatisfy({
                    $0.key == $0.value.palette.id && $0.value.palette.ansi.count == 16
                })
            else { return false }
        }
        let ids = layouts.flatMap { $0.tree.terminals }
        var nodes = Set<UUID>()
        let profileIDs = Set(profiles.map(\.id))
        guard !profiles.isEmpty, profileIDs.count == profiles.count,
            availableHosts.allSatisfy(\.valid),
            shells.values.allSatisfy({ shell in
                (shell.remote == nil || shell.unavailableHost == nil)
                    && (shell.pointsOverride.map { (8...48).contains($0) } ?? true)
                    && (shell.scrollbackOverride.map { (1...100_000).contains($0) } ?? true)
            }),
            profiles.allSatisfy({ (8...72).contains($0.points) && (1...100_000).contains($0.scrollback) }
            ),
            Set(palettes.map(\.id)).count == palettes.count, imported.allSatisfy({ $0.ansi.count == 16 }),
            Set(layouts.map(\.id)).count == layouts.count,
            Set(ids) == Set(shells.keys), ids.count == shells.count,
            shells.allSatisfy({
                $0.key == $0.value.id && !$0.value.folder.isEmpty && $0.value.remote?.valid != false
            })
        else { return false }
        for item in layouts {
            let children = Set(item.tree.terminals)
            guard item.tree.validate(ids: &nodes), children.contains(item.focus),
                (item.panes ?? [:]).allSatisfy({ key, pane in
                    children.contains(key) && key == pane.terminal && (-40...40).contains(pane.zoom)
                        && (pane.profile.map(profileIDs.contains) ?? true)
                })
            else { return false }
        }
        return true
    }

    func owner(of pane: UUID) -> TerminalLayout? {
        layouts.first { $0.tree.terminals.contains(pane) }
    }

    subscript(layout id: UUID) -> TerminalLayout? {
        get { layout.id == id ? layout : others?.first { $0.id == id } }
        set {
            guard let newValue, newValue.id == id else { return }
            if layout.id == id {
                layout = newValue
            } else if let index = others?.firstIndex(where: { $0.id == id }) {
                others?[index] = newValue
            }
        }
    }

    func style(_ id: UUID) -> PaneStyle {
        let state =
            layouts.first { $0.tree.terminals.contains(id) }?.state(id) ?? TerminalPaneState(terminal: id)
        var profile =
            profiles.first { $0.id == (state.profile ?? shells[id]?.defaultProfile) } ?? profiles[0]
        if state.profile == nil, let shell = shells[id] {
            profile = shell.applyingOverrides(to: profile)
        }
        profile.points = min(48, max(8, profile.points + state.zoom))
        return PaneStyle(
            profile: profile, palette: palettes.first { $0.id == profile.theme } ?? .midnight)
    }
}

@MainActor final class Workspace: ObservableObject {
    @Published private var snapshot = SavedWorkspace()
    var saved: SavedWorkspace {
        get { snapshot }
        set {
            do { try publish(newValue) } catch { issue = error.localizedDescription }
        }
    }
    private(set) var drawer: NHDrawerService?
    @Published var profileToEdit: UUID?
    var editorWindow: NSWindow?
    // A rapid detach/dock can be coalesced into one SwiftUI update. Recreate the
    // drawer mount when its NSView was moved, retaining each pane's emulator.
    @Published var drawerMount = UUID()
    @Published var windows: [UUID: NSWindow] = [:]
    var detached: Bool { terminalWindow != nil }
    var terminalWindow: NSWindow? { windows[saved.layout.id] }
    var commandLayout: TerminalLayout? {
        if let id = windows.first(where: { $0.value.isKeyWindow })?.key { return saved[layout: id] }
        return saved.shelf == true || detached || saved.shells.isEmpty ? nil : saved.layout
    }

    func focusPane(_ id: UUID) {
        guard let owner = saved.owner(of: id), owner.focus != id else { return }
        saved[layout: owner.id]?.focus = id
    }

    func updatePane(_ id: UUID, _ change: (inout TerminalPaneState) -> Void) {
        guard let owner = saved.owner(of: id) else { return }
        var state = owner.state(id)
        change(&state)
        saved[layout: owner.id]?.set(state, for: id)
    }
    let controller = NHDrawerWindowController()
    lazy var shortcut = DrawerShortcut { [weak self] in self?.controller.toggle() }
    @Published var issue: String?
    @Published var showingSSH = false
    @Published var confirm: Confirmation?
    @Published private(set) var runtimes: [UUID: PaneRuntime] = [:]
    private var store: LibraryStore
    private(set) var loadFailed = false
    /// Capture the exact process and controller before presenting an alert.
    struct Confirmation: Identifiable {
        enum Action { case close, restart }
        let id = UUID()
        let action: Action
        let shell: Shell
        let lease: UUID
        let record: TerminalRecord?
    }

    func confirmation(_ action: Confirmation.Action, for id: UUID) -> Confirmation? {
        guard let shell = saved.shells[id], let runtime = runtimes[id] else { return nil }
        return Confirmation(
            action: action, shell: shell, lease: runtime.link.lease, record: shell.terminalRecord)
    }

    func request(_ action: Confirmation.Action, for id: UUID) {
        confirm = confirmation(action, for: id)
    }

    func currentLink(for request: Confirmation) -> ShellConnection? {
        let shell = request.shell
        guard saved.shells[shell.id] == shell, let link = runtimes[shell.id]?.link,
            link.lease == request.lease, shell.terminalRecord == request.record
        else { return nil }
        return link
    }

    convenience init(createInitialShell: Bool = false) {
        self.init(
            file: Shell().recordDirectory.deletingLastPathComponent().appendingPathComponent(
                "workspace.json"),
            createInitialShell: createInitialShell)
    }

    init(file: URL, createInitialShell: Bool = false) {
        store = LibraryStore(legacy: file)
        do {
            snapshot = try store.load(createInitialShell: createInitialShell)
            let groups = file.deletingLastPathComponent().appendingPathComponent("groups.json")
            drawer = try NHDrawerService(
                fixed: [NHDrawerTab(.fixed("terminals"), title: "Terminals", placement: .fixed)],
                store: NHDrawerFileStore(url: groups))
            try drawer?.reconcile(resources)
            for id in saved.shells.keys { runtimes[id] = PaneRuntime() }
        } catch {
            loadFailed = true
            issue =
                "Could not restore \(store.file.path). The original workspace is unchanged. \(error.localizedDescription)"
        }
    }

    var resources: Set<NHDrawerResourceID> {
        Set(
            saved.shells.keys.map { NHDrawerResourceID("terminal", $0) }
                + saved.layouts.map { NHDrawerResourceID("layout", $0.id) })
    }

    func publish(_ next: SavedWorkspace) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        let old = resources
        try store.save(next)
        snapshot = next
        if old != resources {
            do { try drawer?.reconcile(resources) } catch { issue = error.localizedDescription }
        }
    }

    func open(_ resource: NHDrawerResourceID) throws {
        guard
            let layout = saved.layouts.first(where: {
                resource.kind == "layout" ? $0.id == resource.id : $0.tree.terminals.contains(resource.id)
            })
        else { throw NHDrawerError.unavailable }
        if let window = windows[layout.id] {
            if resource.kind == "terminal" { focusPane(resource.id) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        var next = saved
        next.others = saved.layouts.filter { $0.id != layout.id }
        next.layout = layout
        if resource.kind == "terminal" { next.layout.focus = resource.id }
        next.shelf = false
        try publish(next)
        drawer?.open(resource)
    }

    func host(named name: String) throws -> SSHHost {
        let candidate = try SSHHost(name)
        return saved.availableHosts.first { $0.destination == candidate.destination } ?? candidate
    }

    func remember(_ host: SSHHost) throws {
        var next = saved
        next.hosts = next.availableHosts.filter { $0.destination != host.destination } + [host]
        for (id, shell) in saved.shells
        where shell.unavailableHost == host.destination || shell.remote?.id == host.id {
            next.shells[id]?.remote = host
            next.shells[id]?.unavailableHost = nil
        }
        try publish(next)
    }

    func forget(_ host: SSHHost) throws {
        guard saved.availableHosts.contains(host) else { throw NHDrawerError.stale }
        var next = saved
        next.hosts = next.availableHosts.filter { $0.id != host.id }
        for (id, shell) in saved.shells where shell.remote?.id == host.id {
            next.shells[id]?.unavailableHost = host.destination
            next.shells[id]?.remote = nil
        }
        try publish(next)
    }

    func delete(_ shell: Shell) throws {
        guard saved.shells[shell.id] == shell, shell.terminalRecord == nil,
            !(runtimes[shell.id]?.task != nil && runtimes[shell.id]?.link.status == "Starting"),
            let owner = saved.layouts.first(where: { $0.tree.terminals.contains(shell.id) }),
            windows[owner.id] == nil
        else { throw RemoteFailure("End the shell and dock its layout before deleting it.") }
        var next = saved
        var layouts = next.layouts
        if let index = layouts.firstIndex(where: { $0.id == owner.id }),
            !layouts[index].remove(shell.id)
        {
            layouts.remove(at: index)
        }
        next.shells[shell.id] = nil
        if let first = layouts.first { next.layout = first }
        next.others = Array(layouts.dropFirst())
        next.shelf = true
        try publish(next)
        let old = runtimes.removeValue(forKey: shell.id)
        old?.task?.cancel()
        old?.link.disconnect()
    }

    func matchingShell(_ draft: Shell) -> Shell? {
        saved.layouts.lazy.flatMap { $0.tree.terminals }.compactMap { self.saved.shells[$0] }.first {
            $0.id != draft.id && $0.unavailableHost == nil && $0.launchLocation == draft.launchLocation
        }
    }

    func finishEditing(_ shell: Shell, original: Shell?, existing: Bool, group: NHDrawerTabID?) throws {
        let resource = NHDrawerResourceID("terminal", shell.id)
        if let host = shell.remote, !saved.availableHosts.contains(host) { throw NHDrawerError.stale }
        if original == nil, let group {
            try drawer?.reload()
            guard drawer?.state.tabs.contains(where: { $0.id == group && $0.isGroup }) == true else {
                throw NHDrawerError.unavailable
            }
        }
        if existing {
            guard saved.shells[shell.id] == shell else { throw NHDrawerError.stale }
        } else {
            try saveShell(shell, original: original, navigate: false)
        }
        guard original == nil else { return }
        if let group {
            try drawer?.linkResource(resource, to: group)
            drawer?.selectTab(group)
        }
        if existing { try open(resource) } else { drawer?.open(resource) }
    }

    func saveShell(_ shell: Shell, original: Shell?, navigate: Bool = true) throws {
        if saved.shells[shell.id] == shell {
            // Retrying a group link after the library save must reuse its original shell.
            try drawer?.reload()
            try drawer?.reconcile(resources)
            return
        }
        guard saved.shells[shell.id] == original, original == nil || original?.remote == shell.remote
        else { throw NHDrawerError.stale }
        var next = saved
        if original == nil {
            next.others = saved.layouts
            next.layout = TerminalLayout(name: shell.title, tree: .pane(shell.id), focus: shell.id)
            next.shelf = false
        }
        next.shells[shell.id] = shell
        try publish(next)
        if original == nil {
            runtimes[shell.id] = PaneRuntime()
            if navigate { drawer?.open(.init("terminal", shell.id)) }
        }
    }

    var active: ShellConnection? { commandLayout.flatMap { runtimes[$0.focus]?.link } }

    func mount(_ id: UUID, _ runtime: PaneRuntime, view: ShellView) {
        guard runtimes[id] === runtime, view.window != nil else { return }
        let link = runtime.link
        if runtime.task != nil {
            link.resize(view)
            return
        }
        connect(id, runtime)
    }

    func startInBackground(_ shell: Shell) {
        let id = shell.id
        guard saved.shells[id] == shell, shell.remote == nil, shell.unavailableHost == nil,
            shell.terminalRecord == nil, let current = runtimes[id], !current.link.hasControl
        else { return }
        if current.task != nil {
            guard current.link.status.hasPrefix("Finished") || current.link.status == "Error" else { return }
            replace(id)
        }
        guard let runtime = runtimes[id] else { return }
        let style = saved.style(id)
        ShellSurface(
            link: runtime.link, points: style.profile.points, zoom: { _ in }, close: {},
            runtime: runtime, style: style
        ).prepareView()
        connect(id, runtime, freshOnly: true)
    }

    private func connect(_ id: UUID, _ runtime: PaneRuntime, freshOnly: Bool = false) {
        guard let shell = saved.shells[id] else { return }
        let link = runtime.link
        guard shell.unavailableHost == nil else {
            link.issue = "Reconnect this SSH host in Settings."
            link.status = "Disconnected"
            return
        }
        link.onRestart = { [weak self] in self?.replace(id) }
        link.onExit = { [weak self, weak runtime] in
            Task { @MainActor [weak runtime] in
                guard self?.runtimes[id] === runtime else { return }
                self?.remove(id)
            }
        }
        runtime.task = Task { [weak self] in
            await link.connect(shell, freshOnly: freshOnly)
            if freshOnly {
                do { try await link.waitForControl() } catch {
                    if !Task.isCancelled { self?.issue = error.localizedDescription }
                }
                self?.objectWillChange.send()
            }
        }
    }

    func replace(_ id: UUID) {
        guard let old = runtimes[id] else { return }
        let draft = old.link.agentDraftForReload
        old.task?.cancel()
        old.link.disconnect()
        let runtime = PaneRuntime()
        if let draft { runtime.link.restoreAgentDraft(draft) }
        runtimes[id] = runtime
    }

    func execute(_ request: Confirmation) {
        Task {
            guard let link = currentLink(for: request) else {
                issue = "The shell changed. Review the pane and retry."
                return
            }
            let shell = request.shell
            switch request.action {
            case .restart:
                await link.restart(shell)
            case .close:
                if request.record != nil {
                    guard link.hasControl else {
                        issue = "Reconnect the pane before stopping its shell."
                        return
                    }
                    guard await link.stop(shell) else { return }
                }
                guard runtimes[shell.id]?.link === link, shell.terminalRecord == nil else { return }
                remove(shell.id)
            }
        }
    }

    func remove(_ id: UUID) {
        guard runtimes[id] != nil else { return }
        // Ending a process never deletes a saved configuration or its membership.
        runtimes[id]?.link.disconnect()
        runtimes[id]?.link.status = "Finished"
        objectWillChange.send()
    }

    func split(beside id: UUID, right: Bool, shell configured: Shell? = nil, profile: UUID? = nil) {
        guard !loadFailed, let owner = saved.owner(of: id), saved.shells[id] != nil,
            var shell = configured ?? saved.shells[id]
        else { return }
        if configured == nil {
            shell.id = UUID()
            if shell.remote == nil, let current = runtimes[id]?.link.activity.directory,
                current.hasPrefix("/")
            {
                shell.folder = current
                shell.bookmark = nil
            }
        }
        var next = saved
        next.shells[shell.id] = shell
        next[layout: owner.id]?.insert(shell.id, beside: id, vertical: right)
        next[layout: owner.id]?.set(
            TerminalPaneState(terminal: shell.id, profile: profile ?? owner.state(id).profile),
            for: shell.id)
        saved = next
        if saved.shells[shell.id] != nil { runtimes[shell.id] = PaneRuntime() }
    }

    func focus(_ id: UUID, arrow: UInt16) {
        guard let window = runtimes[id]?.view?.window, let view = runtimes[id]?.view else { return }
        let from = view.convert(view.bounds, to: nil)
        let candidates = runtimes.compactMap { key, runtime -> (UUID, ShellView, CGFloat)? in
            guard key != id, let target = runtime.view, target.window === window else { return nil }
            let to = target.convert(target.bounds, to: nil)
            let dx = to.midX - from.midX
            let dy = to.midY - from.midY
            guard [123: dx < 0, 124: dx > 0, 125: dy < 0, 126: dy > 0][arrow] == true else { return nil }
            return (key, target, hypot(dx, dy))
        }
        guard let nearest = candidates.min(by: { $0.2 < $1.2 }) else { return }
        focusPane(nearest.0)
        window.makeFirstResponder(nearest.1)
    }
}
