import Combine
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
    var tracksCommands: Bool { remote == nil && unavailableHost == nil && integration != false }
    var title: String {
        name ?? unavailableHost ?? remote?.destination ?? (executable as NSString).lastPathComponent
    }
}

extension TerminalRecord {
    // A daemon can exit without removing its record or Unix socket. A live
    // owner still holds the lock even when its listener is unreachable.
    var hasExited: Bool {
        guard remote == nil else { return false }
        let lock = Darwin.open(socket + ".lock", O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if lock >= 0 {
            defer { Darwin.close(lock) }
            guard flock(lock, LOCK_SH | LOCK_NB) == 0 else { return false }
        } else if errno != ENOENT {
            return false
        }
        // Older daemons can have a listener without a lock. Probe without
        // claiming control or starting a shell. Ambiguous failures stay live.
        do {
            let fd = try TerminalWire.endpoint(socket, listen: false)
            Darwin.close(fd)
        } catch let error as POSIXError where [.ENOENT, .ECONNREFUSED].contains(error.code) {
            return true
        } catch { return false }
        return false
    }
}

extension Shell: ShellConfiguration {
    @MainActor var sessionRecord: TerminalRecord? {
        guard let record = terminalRecord, !record.hasExited else { return nil }
        return record
    }

    var launchLocation: NHTerminalLocation {
        NHTerminalLocation(host: remote?.id, folder: folder, shell: executable)
    }

    var recordDirectory: URL {
        #if DEBUG
        if Bundle.main.bundleIdentifier?.hasPrefix("org.neuralharmonics.Caronte.UpdateTest.") == true {
            return Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Sessions")
        }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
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

extension TerminalLayout {
    var terminalID: UUID { state(focus).terminal }
    var resource: NHDrawerResourceID { .init("terminal", terminalID) }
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
    // Pre-v2 splits could have different launch settings. Retain those only
    // for the lifetime of their existing sessions.
    var legacyPanes: [UUID: Shell]?
    var profiles = [
        TerminalProfile(name: "Development"),
        TerminalProfile(name: "Monitoring", points: 12, theme: "Evergreen", shape: .bar),
        TerminalProfile(name: "Paper", theme: "Paper", blink: false),
    ]
    var catalog: ThemeCatalog?
    var imported: [ShellPalette] = []
    // Older libraries cannot distinguish a local import from a repository install.
    var themeFavorites: Set<String>?
    var themeOrigins: [String: ThemeOrigin]?
    var palettes: [ShellPalette] { NHThemeLibrary.builtIns + imported }
    init() {
        let first = Shell()
        shells = [first.id: first]
        layout = TerminalLayout(name: "Terminal", tree: .pane(first.id), focus: first.id)
    }

    func layout(for terminal: UUID) -> TerminalLayout? {
        layouts.first { $0.terminalID == terminal }
    }

    func paneShell(_ id: UUID) -> Shell? {
        guard let layout = owner(of: id) else { return nil }
        let state = layout.state(id)
        guard var shell = legacyPanes?[id] ?? shells[state.terminal] else { return nil }
        shell.id = id
        if id != state.terminal { shell.startupCommand = nil }
        if let path = state.directory, path != shell.folder {
            shell.folder = path
            shell.bookmark = nil
        }
        return shell
    }

    // The last exit leaves a launch configuration, never a request to start
    // the old split tree. Keep the layout ID for window placement.
    @discardableResult mutating func discardPane(_ id: UUID) -> Bool {
        guard var owner = owner(of: id) else { return false }
        legacyPanes?[id] = nil
        let terminal = owner.terminalID
        let remaining = owner.remove(id)
        if !remaining {
            owner.tree = .pane(terminal)
            owner.focus = terminal
            owner.panes = nil
            if layout.id == owner.id { shelf = true }
        }
        self[layout: owner.id] = owner
        return remaining
    }

    var valid: Bool { validate(legacy: false) }

    func validate(legacy: Bool) -> Bool {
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
            (Array(shells.values) + Array((legacyPanes ?? [:]).values)).allSatisfy({ shell in
                (shell.remote == nil || shell.unavailableHost == nil)
                    && (shell.pointsOverride.map { (8...48).contains($0) } ?? true)
                    && (shell.scrollbackOverride.map { (1...100_000).contains($0) } ?? true)
            }),
            profiles.allSatisfy({ (8...72).contains($0.points) && (1...100_000).contains($0.scrollback) }
            ),
            Set(palettes.map(\.id)).count == palettes.count, imported.allSatisfy({ $0.ansi.count == 16 }),
            Set(layouts.map(\.id)).count == layouts.count,
            Set(ids).count == ids.count,
            legacy ? Set(ids) == Set(shells.keys)
                : (layouts.count == shells.count && Set(layouts.map(\.terminalID)) == Set(shells.keys)),
            (legacyPanes ?? [:]).allSatisfy({
                !legacy && ids.contains($0.key) && shells[$0.key] == nil && $0.key == $0.value.id
                    && !$0.value.folder.isEmpty && $0.value.remote?.valid != false
            }),
            shells.allSatisfy({
                $0.key == $0.value.id && !$0.value.folder.isEmpty && $0.value.remote?.valid != false
            })
        else { return false }
        for item in layouts {
            let children = Set(item.tree.terminals)
            guard item.tree.validate(ids: &nodes), children.contains(item.focus),
                children.allSatisfy({ id in
                    let root = item.state(id).terminal
                    return legacy ? root == id : root == item.terminalID && (id == root || shells[id] == nil)
                }),
                (item.panes ?? [:]).allSatisfy({ key, pane in
                    children.contains(key) && (-40...40).contains(pane.zoom)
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

    // Each layout represents one terminal. Its default can still be used by a new split.
    func terminalCount(using profile: UUID) -> Int {
        let ids = Set(profiles.map(\.id))
        func usesDefault(_ shell: Shell?) -> Bool {
            if let id = shell?.defaultProfile, ids.contains(id) { return id == profile }
            return profiles.first?.id == profile
        }
        return layouts.filter { layout in
            usesDefault(shells[layout.terminalID]) || layout.tree.terminals.contains { pane in
                if layout.state(pane).profile == profile { return true }
                guard let legacy = legacyPanes?[pane] else { return false }
                return usesDefault(legacy)
            }
        }.count
    }

    func palette(for profile: TerminalProfile) -> ShellPalette {
        palettes.first { $0.id == profile.theme } ?? .midnight
    }

    func style(_ id: UUID) -> PaneStyle {
        let state =
            layouts.first { $0.tree.terminals.contains(id) }?.state(id) ?? TerminalPaneState(terminal: id)
        let config = legacyPanes?[id] ?? shells[state.terminal]
        let explicit = profiles.first { $0.id == state.profile }
        var profile = explicit ?? profiles.first { $0.id == config?.defaultProfile } ?? profiles[0]
        if let shell = config {
            profile = shell.applyingOverrides(to: profile, explicitProfile: explicit != nil)
        }
        profile.points = min(48, max(8, profile.points + state.zoom))
        return PaneStyle(
            profile: profile, palette: palette(for: profile))
    }
}

@MainActor final class Workspace: ObservableObject {
    let sessions = SessionActivityFeed()
    private var visibility: AnyCancellable?
    @Published private var snapshot = SavedWorkspace()

    func panes(_ layout: TerminalLayout) -> [SessionPane] {
        layout.tree.terminals.compactMap { id in
            guard let shell = saved.paneShell(id) else { return nil }
            let link = runtimes[id]?.link
            let state = sessions.activity(for:id) ?? SessionActivity(.unknown, live: link?.hasControl == true)
            let context = shell.remote?.destination ?? (shell.folder as NSString).abbreviatingWithTildeInPath
            return SessionPane(id: id, name: layout.state(id).displayName ?? saved.legacyPanes?[id]?.name,
                               context: context, activity: state)
        }
    }

    func refreshVisibility() {
        let hidden = saved.layouts.filter { layout in
            if let window = windows[layout.id] { return !window.isVisible || window.isMiniaturized }
            return saved.layout.id != layout.id || saved.shelf == true ||
                controller.window?.isVisible != true || controller.window?.isMiniaturized == true
        }
        sessions.setHidden(Set(hidden.flatMap { $0.tree.terminals }))
    }

    func reveal(_ id: UUID) {
        guard let layout = saved.owner(of:id), let record = saved.paneShell(id)?.sessionRecord,
              sessions.observes(record), sessions.values[id]?.live == true else {
            issue = "This session is no longer available. Open the saved terminal to start again."
            controller.show()
            return
        }
        do {
            let current = try resolve(layout.resource)
            guard current.tree.terminals.contains(id), saved.paneShell(id)?.terminalRecord == record else {
                throw NHDrawerError.stale
            }
            focusPane(id)
            maximized[current.id] = nil
            if let window = windows[current.id] { foreground(window,layoutID:current.id) }
            else { try open(current.resource); controller.show(focusingContent:true) }
            sessions.acknowledge(id)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.saved.owner(of:id)?.focus == id, let view = self.runtimes[id]?.view,
                      view.window?.attachedSheet == nil else { return }
                view.window?.makeFirstResponder(view)
            }
        } catch { issue = error.localizedDescription }
    }
    var saved: SavedWorkspace {
        get { snapshot }
        set {
            do { try publish(newValue) } catch { issue = error.localizedDescription }
        }
    }
    private(set) var drawer: NHDrawerService?
    @Published var settingsPage: SettingsPage = .appearance
    @Published var profileToEdit: UUID?
    var settingsWindow: NSPanel?
    var editorWindow: NSWindow?
    // A rapid detach/dock can be coalesced into one SwiftUI update. Recreate the
    // drawer mount when its NSView was moved, retaining each pane's emulator.
    @Published var drawerMount = UUID()
    @Published var windows: [UUID: NSWindow] = [:]
    var detached: Bool { terminalWindow != nil }
    var terminalWindow: NSWindow? { windows[saved.layout.id] }
    var commandLayout: TerminalLayout? {
        if let id = windows.first(where: { $0.value.isKeyWindow })?.key { return saved[layout: id] }
        if editorWindow?.isKeyWindow == true || settingsWindow?.isKeyWindow == true { return nil }
        return saved.shelf == true || detached || saved.shells.isEmpty ? nil : saved.layout
    }

    @Published private(set) var maximized: [UUID: UUID] = [:]

    func toggleMaximize(_ id: UUID) {
        guard let owner = saved.owner(of: id), owner.tree.terminals.count > 1 else { return }
        focusPane(id)
        maximized[owner.id] = maximized[owner.id] == id ? nil : id
    }

    func focusPane(_ id: UUID) {
        guard let owner = saved.owner(of: id), owner.focus != id else { return }
        if maximized[owner.id] != nil { maximized[owner.id] = nil }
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
    private var reattaching = Set<UUID>()
    @Published private(set) var endingTerminals = Set<UUID>()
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

    func needsSessionCheck(_ shell: Shell) -> Bool {
        if let runtime = runtimes[shell.id], runtime.link.hasControl ||
            (runtime.task != nil && runtime.link.status == "Starting") { return true }
        // A damaged record is still unverified. A readable record can outlive its daemon.
        guard let record = shell.terminalRecord else {
            return FileManager.default.fileExists(atPath: shell.recordDirectory.appendingPathComponent(shell.id.uuidString).path)
        }
        return !record.hasExited
    }

    func confirmation(_ action: Confirmation.Action, for id: UUID) -> Confirmation? {
        guard let shell = saved.paneShell(id), let runtime = runtimes[id] else { return nil }
        return Confirmation(
            action: action, shell: shell, lease: runtime.link.lease, record: shell.terminalRecord)
    }

    func closePane(_ id: UUID) {
        guard let request = confirmation(.close, for: id), let link = currentLink(for: request) else { return }
        if !needsSessionCheck(request.shell) {
            remove(id)
        } else if !link.hasControl || request.record == nil {
            issue = "Reconnect the pane before stopping its shell."
        } else if sessions.values[id]?.kind == .jobs || !link.promptReady || link.activity.started != nil || link.alternate || request.shell.startupCommand != nil
            || link.activity.directory == nil || link.agent.running || link.agent.paused || link.agent.restartOffer != nil {
            confirm = request
        } else {
            execute(request)
        }
    }

    func request(_ action: Confirmation.Action, for id: UUID) {
        confirm = confirmation(action, for: id)
    }

    func currentLink(for request: Confirmation) -> ShellConnection? {
        let shell = request.shell
        guard saved.paneShell(shell.id) == shell, let link = runtimes[shell.id]?.link,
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
            let initialLaunch = createInitialShell && !FileManager.default.fileExists(atPath: store.file.path)
                && !FileManager.default.fileExists(atPath: file.path)
            snapshot = try store.load(createInitialShell: createInitialShell)
            let groups = file.deletingLastPathComponent().appendingPathComponent("groups.json")
            drawer = try NHDrawerService(
                fixed: [NHDrawerTab(.fixed("terminals"), title: "Terminals", placement: .fixed)],
                store: NHDrawerFileStore(url: groups))
            try drawer?.reconcile(resources)
            var restored = snapshot
            for layout in snapshot.layouts {
                for id in layout.tree.terminals {
                    guard let shell = snapshot.paneShell(id) else { continue }
                    if needsSessionCheck(shell) { reattaching.insert(id) }
                    else if !initialLaunch { restored.discardPane(id) }
                }
            }
            if restored.layouts != snapshot.layouts {
                try publish(restored)
            } else {
                snapshot = restored
            }
            sessions.changed = { [weak self] in
                self?.sessions.updateDockBadge()
                self?.objectWillChange.send()
            }
            visibility = SessionActivityFeed.observeVisibility { [weak self] in self?.refreshVisibility() }
            for id in saved.layouts.flatMap({ $0.tree.terminals }) {
                runtimes[id] = PaneRuntime()
                if let record = saved.paneShell(id)?.sessionRecord { sessions.observe(record) }
            }
            refreshVisibility()
        } catch {
            loadFailed = true
            issue =
                "Could not restore \(store.file.path). The original workspace is unchanged. \(error.localizedDescription)"
        }
    }

    var resources: Set<NHDrawerResourceID> {
        Set(saved.layouts.map(\.resource))
    }

    func publish(_ next: SavedWorkspace) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        let old = resources
        try store.save(next)
        snapshot = next
        refreshVisibility()
        if old != resources {
            do { try drawer?.reconcile(resources) } catch { issue = error.localizedDescription }
        }
    }

    func resolve(_ resource: NHDrawerResourceID) throws -> TerminalLayout {
        guard let layout = saved.layouts.first(where: {
            resource.kind == "layout" ? $0.id == resource.id : $0.resource == resource
        }) else { throw NHDrawerError.unavailable }
        guard !endingTerminals.contains(layout.terminalID) else {
            throw RemoteFailure("This terminal is stopping.")
        }
        // A daemon may have exited while its window was closed.
        for id in layout.tree.terminals where reattaching.contains(id) {
            if let shell = saved.paneShell(id), !needsSessionCheck(shell) { remove(id) }
        }
        guard let current = saved[layout: layout.id] else { throw NHDrawerError.unavailable }
        return current
    }

    func open(_ resource: NHDrawerResourceID) throws {
        let layout = try resolve(resource)
        if let window = windows[layout.id] {
            foreground(window, layoutID: layout.id)
            return
        }
        var next = saved
        next.others = saved.layouts.filter { $0.id != layout.id }
        next.layout = layout
        next.shelf = false
        try publish(next)
        drawer?.open(layout.resource)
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

    func hasSessions(_ layout: TerminalLayout) -> Bool {
        layout.tree.terminals.compactMap(saved.paneShell).contains { needsSessionCheck($0) }
    }

    struct TerminalRequest {
        enum Action { case stop, delete }
        let action: Action
        let shell: Shell
        let layoutID: UUID
        let sessions: [Confirmation]
    }

    // Snapshot the exact pane sessions before showing the destructive prompt.
    func terminalRequest(_ action: TerminalRequest.Action, for shell: Shell) throws -> TerminalRequest {
        guard saved.shells[shell.id] == shell, let layout = saved.layout(for: shell.id),
            !endingTerminals.contains(shell.id) else { throw NHDrawerError.stale }
        let sessions = try sessionTargets(in: shell.id).map { pane in
            guard let request = confirmation(.close, for: pane.id) else { throw NHDrawerError.stale }
            return request
        }
        return TerminalRequest(action: action, shell: shell, layoutID: layout.id, sessions: sessions)
    }

    func endTerminal(_ request: TerminalRequest) async throws {
        let shell = request.shell
        guard saved.shells[shell.id] == shell, saved.layout(for: shell.id)?.id == request.layoutID,
            endingTerminals.insert(shell.id).inserted else { throw NHDrawerError.stale }
        defer { endingTerminals.remove(shell.id) }

        if let failure = await endSessions(request.sessions, in: shell.id) {
            let summary = failure.beganStopping
                ? "Some panes may have stopped. The terminal is still saved."
                : "No panes were stopped. Check these sessions and try again."
            throw RemoteFailure(summary + "\n\n" + failure.details.joined(separator: "\n"))
        }
        guard saved.shells[shell.id] == shell, let owner = saved.layout(for: shell.id),
            owner.id == request.layoutID, !hasSessions(owner) else { throw NHDrawerError.stale }

        // Temporary connections used for unopened panes have no onExit callback.
        // Finalize the entire window even when none of its panes was mounted.
        var next = saved
        switch request.action {
        case .stop:
            for id in owner.tree.terminals { next.discardPane(id) }
        case .delete:
            let layouts = next.layouts.filter { $0.id != owner.id }
            next.shells[shell.id] = nil
            for id in owner.tree.terminals { next.legacyPanes?[id] = nil }
            if let first = layouts.first { next.layout = first }
            next.others = Array(layouts.dropFirst())
            if saved.layout.id == owner.id { next.shelf = true }
        }
        try publish(next)
        windows[owner.id]?.close()
        maximized[owner.id] = nil
        for id in owner.tree.terminals { discardRuntime(id) }
        if request.action == .stop {
            if drawer?.state.current == owner.resource { drawer?.back() }
            runtimes[shell.id] = PaneRuntime()
        }
    }

    func matchingShell(_ draft: Shell) -> Shell? {
        saved.layouts.compactMap { saved.shells[$0.terminalID] }.first {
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
        if let layout = next.layout(for: shell.id) {
            next[layout: layout.id]?.name = shell.title
        }
        try publish(next)
        if original == nil {
            runtimes[shell.id] = PaneRuntime()
            if navigate { drawer?.open(.init("terminal", shell.id)) }
        } else if let layout = saved.layout(for: shell.id) {
            // A hidden pane can still receive commands from a running agent.
            for id in layout.tree.terminals {
                guard let link = runtimes[id]?.link, let pane = saved.paneShell(id) else { continue }
                configureHistory(id, shell: pane, link: link)
            }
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
        guard saved.shells[id] == shell, shell.unavailableHost == nil,
            let layout = try? resolve(.init("terminal", id)), !hasSessions(layout),
            let current = runtimes[id], current.canStartInBackground
        else { return }
        if current.task != nil { replace(id) }
        guard let runtime = runtimes[id] else { return }
        let style = saved.style(id)
        ShellSurface(
            link: runtime.link, points: style.profile.points, zoom: { _ in }, close: {},
            runtime: runtime, style: style
        ).prepareView()
        connect(id, runtime, freshOnly: true)
        objectWillChange.send()
    }

    private func configureHistory(_ id: UUID, shell: Shell, link: ShellConnection) {
        let profile = saved.style(id).profile
        let enabled = profile.blocks ?? UserDefaults.standard.bool(forKey: "terminalBlocks")
        link.configureCommandHistory(
            enabled: shell.tracksCommands && link.shellIntegrationEnabled != false && enabled,
            scrollback: profile.scrollback, cacheLargeResults: UserDefaults.standard.bool(forKey: "cacheCommandOutput"))
    }

    private func connect(_ id: UUID, _ runtime: PaneRuntime, freshOnly: Bool = false) {
        guard let shell = saved.paneShell(id) else { return }
        let link = runtime.link
        configureHistory(id, shell: shell, link: link)
        guard shell.unavailableHost == nil else {
            link.issue = "Reconnect this SSH host in Settings."
            link.status = "Disconnected"
            return
        }
        runtime.observation = link.$status.removeDuplicates()
            .combineLatest(link.agent.objectWillChange.receive(on: DispatchQueue.main)
                .map { [weak link] _ in link?.agent.activity == .needsInput }
                .prepend(link.agent.activity == .needsInput).removeDuplicates())
            .receive(on: DispatchQueue.main).sink { [weak self, weak runtime] status, waiting in
                guard let self, let runtime, self.runtimes[id] === runtime else { return }
                if status == "Running", let record = self.saved.paneShell(id)?.sessionRecord { self.sessions.observe(record) }
                self.sessions.setNeedsInput(waiting, for: id)
                self.objectWillChange.send()
            }
        let existingOnly = reattaching.contains(id) || needsSessionCheck(shell)
        if existingOnly { reattaching.insert(id) }
        link.onRestart = { [weak self] in
            self?.reattaching.remove(id)
            self?.replace(id)
        }
        link.onExit = { [weak self, weak runtime] in
            Task { @MainActor [weak runtime] in
                guard let self, let runtime, self.runtimes[id] === runtime else { return }
                if shell.remote != nil && runtime.link.status == "Finished (255)" {
                    self.sessions.receive(id, SessionActivity(.disconnected, live: false))
                }
                if freshOnly && shell.remote != nil && runtime.view?.window == nil
                    && runtime.link.status == "Finished (255)" {
                    self.issue = "SSH ended for " + shell.title + ". Check the host and choose Open to retry interactively."
                }
                self.remove(id)
            }
        }
        runtime.task = Task { [weak self, weak runtime] in
            await link.connect(shell, existingOnly: existingOnly, freshOnly: freshOnly)
            guard !Task.isCancelled, self?.runtimes[id] === runtime else { return }
            if link.status != "Error" { self?.reattaching.insert(id) }
            if existingOnly && link.status == "Error" && self?.needsSessionCheck(shell) == false {
                self?.remove(id)
                return
            }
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
            if case .close = request.action, request.record != nil, !needsSessionCheck(request.shell) { return }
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

    private func discardRuntime(_ id: UUID) {
        if saved.owner(of:id) == nil || sessions.values[id]?.live == true { sessions.forget(id) }
        reattaching.remove(id)
        let runtime = runtimes.removeValue(forKey: id)
        runtime?.task?.cancel()
        runtime?.link.disconnect()
        if confirm?.shell.id == id { confirm = nil }
    }

    private func remove(_ id: UUID) {
        guard let owner = saved.owner(of: id), runtimes[id] != nil else { return }
        var next = saved
        let remaining = next.discardPane(id)
        do { try publish(next) } catch {
            issue = error.localizedDescription
            return
        }
        maximized[owner.id] = nil
        discardRuntime(id)
        if remaining {
            let focus = next[layout: owner.id]!.focus
            DispatchQueue.main.async { [weak self] in
                guard let self, saved[layout: owner.id]?.focus == focus,
                    let view = runtimes[focus]?.view else { return }
                view.window?.makeFirstResponder(view)
            }
        } else {
            windows[owner.id]?.close()
            if drawer?.state.current == owner.resource { drawer?.back() }
            runtimes[owner.terminalID] = PaneRuntime()
        }
    }

    func split(beside id: UUID, right: Bool, profile: UUID? = nil) {
        guard !loadFailed, let owner = saved.owner(of: id), !endingTerminals.contains(owner.terminalID),
            let shell = saved.paneShell(id) else { return }
        let pane = UUID()
        var path = shell.folder
        if shell.remote == nil, let current = runtimes[id]?.link.activity.directory, current.hasPrefix("/") {
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath: current, isDirectory: &directory), directory.boolValue {
                path = current
            }
        }
        let state = TerminalPaneState(terminal: owner.terminalID, directory: path,
            profile: profile ?? owner.state(id).profile)
        var next = saved
        next[layout: owner.id]?.insert(pane, beside: id, vertical: right)
        next[layout: owner.id]?.set(state, for: pane)
        if saved.legacyPanes?[id] != nil {
            var copy = shell
            copy.id = pane
            next.legacyPanes?[pane] = copy
        }
        do { try publish(next) } catch {
            issue = error.localizedDescription
            return
        }
        maximized[owner.id] = nil
        runtimes[pane] = PaneRuntime()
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

extension PaneRuntime {
    // The connection task remains attached after launch, even on a failed attempt.
    var canStartInBackground: Bool {
        !link.hasControl && (task == nil || link.status == "Error" || link.status == "Disconnected"
            || link.status.hasPrefix("Finished"))
    }
}

extension Workspace: NHThemeStore {
    var themePreviewProject: String { "Caronte" }
    var profiles: [TerminalProfile] { saved.profiles }
    var themeLibrary: NHThemeLibrary {
        NHThemeLibrary(installed: saved.imported, catalog: saved.catalog,
            favorites: saved.themeFavorites ?? [], origins: saved.themeOrigins ?? [:])
    }

    func editThemes(_ change: (inout NHThemeLibrary) throws -> Void) throws {
        var library = themeLibrary
        try change(&library)
        guard library != themeLibrary else { return }
        var next = saved
        next.imported = library.installed
        next.catalog = library.catalog
        next.themeFavorites = library.favorites
        next.themeOrigins = library.origins
        try publish(next)
    }

    func applyTheme(_ name: String, to profile: TerminalProfile) throws {
        var next = saved
        guard let index = next.profiles.firstIndex(of: profile),
            next.palettes.contains(where: { $0.id == name }) else {
            throw RemoteFailure("The profile or theme changed. Select it again.")
        }
        next.profiles[index].theme = name
        try publish(next)
    }
}
