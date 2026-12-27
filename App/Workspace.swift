import SwiftUI
import TerminalKit

struct Shell: Codable, Identifiable {
    var id = UUID()
    var remote: RemoteHost?
    var folder = NSHomeDirectory()
    var executable = getpwuid(getuid()).map { String(cString: $0.pointee.pw_shell) } ?? "/bin/zsh"
    var integration: Bool? = true
    var startupCommand: String?
    var bookmark: Data?
    var title: String { remote?.destination ?? (executable as NSString).lastPathComponent }
}

extension Shell: ShellConfiguration {
    var recordDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Neural Harmonics/SwiftTerm/Sessions")
    }
    var remoteHost: RemoteHost? { remote }
    func validateDirectory() async throws -> String {
        if let remote {
            _ = try await Task.detached { try RemoteHelperManager(destination: remote.destination).connect(remote) }.value
        } else {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw RemoteFailure("The starting directory is unavailable.")
            }
        }
        return folder
    }
}

struct SavedWorkspace: Codable {
    var layout: TerminalLayout
    var shells: [UUID: Shell]
    var profiles = [
        TerminalProfile(name: "Development"),
        TerminalProfile(name: "Monitoring", points: 12, theme: "Evergreen", shape: .bar),
        TerminalProfile(name: "Paper", theme: "Paper", blink: false)
    ]
    var imported: [ShellPalette] = []
    var palettes: [ShellPalette] { [.midnight, .evergreen, .paper] + imported }
    init() {
        let first = Shell()
        shells = [first.id: first]
        layout = TerminalLayout(name: "Terminal", tree: .pane(first.id), focus: first.id)
    }

    var valid: Bool {
        let ids = layout.tree.terminals
        return Set(ids) == Set(shells.keys) && ids.count == shells.count && ids.contains(layout.focus)
            && shells.allSatisfy { $0.key == $0.value.id } && !profiles.isEmpty
    }

    func style(_ id: UUID) -> PaneStyle {
        let state = layout.state(id)
        var profile = profiles.first { $0.id == state.profile } ?? profiles[0]
        profile.points = min(48, max(8, profile.points + state.zoom))
        return PaneStyle(profile: profile, palette: palettes.first { $0.id == profile.theme } ?? .midnight)
    }
}

@MainActor final class Workspace: ObservableObject {
    @Published var saved: SavedWorkspace { didSet { persist() } }
    @Published var issue: String?
    @Published var showingSSH = false
    @Published var confirm: Confirmation?
    @Published private(set) var runtimes: [UUID: PaneRuntime] = [:]
    private let file: URL
    private(set) var loadFailed = false
    enum Confirmation: Identifiable {
        case close(UUID), restart(UUID)
        var id: UUID {
            switch self { case .close(let id), .restart(let id): return id }
        }
    }

    convenience init() { self.init(file: Shell().recordDirectory.deletingLastPathComponent().appendingPathComponent("workspace.json")) }

    init(file: URL) {
        self.file = file
        saved = SavedWorkspace()
        do {
            let stored = try JSONDecoder().decode(SavedWorkspace.self, from: Data(contentsOf: file))
            guard stored.valid else { throw CocoaError(.fileReadCorruptFile) }
            saved = stored
        } catch CocoaError.fileReadNoSuchFile {
            persist()
        } catch {
            loadFailed = true
            issue = "Could not restore \(file.path). The file is unchanged. \(error.localizedDescription)"
            return
        }
        for id in saved.layout.tree.terminals { runtimes[id] = PaneRuntime() }
    }

    private func persist() {
        guard !loadFailed, saved.valid else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(saved).write(to: file, options: .atomic)
        } catch {
            issue = "Could not save \(file.path). \(error.localizedDescription)"
        }
    }

    var active: ShellConnection? { runtimes[saved.layout.focus]?.link }

    func mount(_ id: UUID, _ runtime: PaneRuntime, view: ShellView) {
        guard runtimes[id] === runtime, view.window != nil else { return }
        let link = runtime.link
        if runtime.task != nil { link.resize(view); return }
        guard let shell = saved.shells[id] else { return }
        link.onRestart = { [weak self] in self?.replace(id) }
        link.onExit = { [weak self] in
            Task { @MainActor in self?.remove(id) }
        }
        runtime.task = Task { await link.connect(shell) }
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

    func execute(_ action: Confirmation) {
        guard let shell = saved.shells[action.id], let link = runtimes[action.id]?.link else { return }
        Task {
            switch action {
            case .restart: await link.restart(shell)
            case .close:
                if shell.terminalRecord != nil {
                    guard link.hasControl else { issue = "Reconnect the pane before stopping its shell."; return }
                    guard await link.stop(shell) else { return }
                }
                remove(shell.id)
            }
        }
    }

    func remove(_ id: UUID) {
        guard runtimes[id] != nil else { return }
        if saved.layout.tree.terminals.count == 1 {
            runtimes[id]?.link.disconnect()
            runtimes[id]?.link.status = "Finished"
            return
        }
        let runtime = runtimes.removeValue(forKey: id)
        runtime?.task?.cancel()
        runtime?.link.disconnect()
        var next = saved
        _ = next.layout.remove(id)
        next.shells[id] = nil
        saved = next
    }

    func split(beside id: UUID, right: Bool, shell configured: Shell? = nil) {
        guard !loadFailed, saved.shells[id] != nil, var shell = configured ?? saved.shells[id] else { return }
        if configured == nil {
            shell.id = UUID()
            if let current = runtimes[id]?.link.activity.directory, current.hasPrefix("/") {
                shell.folder = current
                shell.bookmark = nil
            }
        }
        var next = saved
        next.shells[shell.id] = shell
        next.layout.insert(shell.id, beside: id, vertical: right)
        next.layout.set(TerminalPaneState(terminal: shell.id, profile: next.layout.state(id).profile), for: shell.id)
        runtimes[shell.id] = PaneRuntime()
        saved = next
    }

    func focus(_ id: UUID, arrow: UInt16) {
        guard let window = runtimes[id]?.view?.window, let view = runtimes[id]?.view else { return }
        let from = view.convert(view.bounds, to: nil)
        let candidates = runtimes.compactMap { key, runtime -> (UUID, ShellView, CGFloat)? in
            guard key != id, let target = runtime.view, target.window === window else { return nil }
            let to = target.convert(target.bounds, to: nil)
            let dx = to.midX - from.midX, dy = to.midY - from.midY
            guard [123: dx < 0, 124: dx > 0, 125: dy < 0, 126: dy > 0][arrow] == true else { return nil }
            return (key, target, hypot(dx, dy))
        }
        guard let nearest = candidates.min(by: { $0.2 < $1.2 }) else { return }
        saved.layout.focus = nearest.0
        window.makeFirstResponder(nearest.1)
    }
}
