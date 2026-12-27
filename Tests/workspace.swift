import NHTerminalUI
import NHDrawer
import NHUI
import SwiftTerm
import SwiftUI
import TerminalKit

@testable import CaronteApp

@MainActor func run() throws {
    let home = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath().path
    let directory = Shell().recordDirectory.resolvingSymlinksInPath().path
    precondition(directory.hasPrefix(home + "/"), "\(directory) outside \(home)")
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    let broken = URL(fileURLWithPath: home).appendingPathComponent("broken.json")
    let damaged = Data("invalid".utf8)
    try damaged.write(to: broken)
    let recovered = Workspace(file: broken)
    recovered.split(beside: recovered.saved.layout.focus, right: true)
    let unchanged = try Data(contentsOf: broken)
    precondition(recovered.loadFailed && recovered.runtimes.isEmpty && unchanged == damaged)
    try libraryTests(root: URL(fileURLWithPath: home).appendingPathComponent("migration"))
    let workspace = Workspace(createInitialShell: true)
    precondition(!workspace.loadFailed && workspace.issue == nil)
    let providers = Providers()
    let first = workspace.saved.layout.focus
    workspace.saved.shells[first]?.executable = "/bin/bash"
    workspace.saved.shells[first]?.folder = home
    let window = NSWindow(
        contentRect: NSRect(x: 80, y: 80, width: 1000, height: 660),
        styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
        rootView: Drawer(workspace: workspace, service: workspace.drawer!).environmentObject(providers))
    window.makeKeyAndOrderFront(nil)
    func wait(_ label: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(label.hasPrefix("live") ? 100 : 15)
        while !condition() {
            precondition(
                Date() < deadline,
                label + " "
                    + workspace.runtimes.values.map {
                        $0.link.status + " " + $0.link.issue + " " + $0.link.agent.status
                    }.joined(separator: " / "))
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
    }
    let a = workspace.active!
    wait("provider-free shell") { a.hasControl && a.promptReady }
    let firstSecret = workspace.saved.shells[first]!.terminalRecord!.secret
    let runtime = workspace.runtimes[first]
    workspace.detach(providers)
    wait("detached owner") { runtime?.view?.window === workspace.terminalWindow && workspace.detached }
    let firstWindow = workspace.terminalWindow!
    let separate = Shell(name: "Independent", folder: home, executable: "/bin/bash")
    try workspace.saveShell(separate, original: nil)
    let extra = workspace.runtimes[separate.id]!
    wait("second independent shell") { extra.link.hasControl && extra.view?.window === window }
    workspace.detach(providers)
    wait("two detached windows") { workspace.windows.count == 2 && extra.view?.window === workspace.terminalWindow }
    try workspace.open(.init("terminal", first))
    precondition(runtime?.view?.window === firstWindow && workspace.runtimes[first] === runtime)
    workspace.updatePane(first) { $0.zoom = 1 }
    precondition(workspace.saved.owner(of: first)?.state(first).zoom == 1)
    precondition(workspace.saved.owner(of: separate.id)?.state(separate.id).zoom == 0)
    workspace.updatePane(first) { $0.zoom = 0 }
    workspace.execute(.close(separate.id))
    wait("independent shell exit") { separate.terminalRecord == nil }
    workspace.terminalWindow?.performClose(nil)
    try workspace.delete(separate)
    firstWindow.performClose(nil)
    try workspace.open(.init("terminal", first))
    wait("docked owner") { !workspace.detached && runtime?.view?.window === window }
    precondition(workspace.runtimes[first] === runtime && a.hasControl)
    precondition(workspace.saved.shells[first]!.terminalRecord?.secret == firstSecret)
    print("PASS detach and dock preserve the runtime and shell session")
    a.view!.send(txt: "printf 'αβγ-%d\\n' 123\r")
    wait("unicode") { a.screenText.contains("αβγ-123") && a.promptReady }
    let preview = NSHostingView(
        rootView: LivePanePreview(
            record: workspace.saved.shells[first]!.terminalRecord!, style: workspace.saved.style(first)))
    preview.frame = NSRect(x: 0, y: 0, width: 210, height: 115)
    window.contentView!.addSubview(preview)
    func previewContains(_ text: String, in view: NSView) -> Bool {
        if let terminal = view as? TerminalView {
            return String(decoding: terminal.getTerminal().getBufferAsData(), as: UTF8.self).contains(text)
        }
        return view.subviews.contains { previewContains(text, in: $0) }
    }
    wait("initial pane preview") { previewContains("αβγ-123", in: preview) }
    a.view!.send(txt: "printf 'preview-%d\\n' 456\r")
    wait("live pane preview") { previewContains("preview-456", in: preview) && a.promptReady }
    preview.removeFromSuperview()
    precondition(a.hasControl)
    print("PASS live preview updated without taking control")
    a.finder.open()
    a.finder.update("αβγ-123")
    precondition(!a.finder.missing)
    a.finder.close()
    workspace.split(beside: first, right: true)
    let second = workspace.saved.layout.focus
    let b = workspace.active!
    wait("split") { b.hasControl && b.promptReady && a.view?.window === window }
    workspace.saved.layout.set(
        TerminalPaneState(terminal: second, profile: workspace.saved.profiles[1].id), for: second)
    wait("profile") { (b.view as? ShellView)?.paneStyle?.profile.name == "Monitoring" }
    precondition(Workspace().saved.layout == workspace.saved.layout)
    print("PASS provider-free shell, Unicode, search, split and saved pane profile")
    for name in ["Claude", "Codex"] {
        let agent = a.agent
        a.showAgent = true
        agent.provider = name
        agent.request = "Verify the disposable shell."
        agent.run(a, path: URL(fileURLWithPath: "Tests/provider.py").path)
        wait(name + " approval") { agent.proposal != nil || !agent.running }
        guard let proposal = agent.proposal, proposal.operation.value == "echo isolated" else {
            fatalError(agent.status)
        }
        workspace.saved.layout.focus = second
        b.agent.decide(proposal.id, .session)
        precondition(agent.proposal?.id == proposal.id && b.agent.permissions.isEmpty)
        agent.decide(proposal.id, .session)
        wait("read approval") { agent.proposal?.permission == .history }
        agent.decide(agent.proposal!.id, .once)
        wait("MCP result") { !agent.running }
        precondition(agent.entries.last?.text == "Verified pane" && !b.screenText.contains("isolated"))
        agent.revokeAll()
        precondition(agent.permissions.isEmpty)
        print("PASS scripted", name, "pane-specific execution, read, revocation")
    }
    if let cli = ProcessInfo.processInfo.environment["SWIFTTERM_LIVE_PROVIDER"],
        let path = ProcessInfo.processInfo.environment["SWIFTTERM_LIVE_PATH"]
    {
        let token = UUID().uuidString
        a.view!.send(txt: "test_value=" + token + "\r")
        wait("test value") { a.promptReady && a.recent.last?.command.contains(token) == true }
        let agent = a.agent
        agent.endSession()
        agent.provider = cli
        let before = a.receipt
        agent.request =
            "Use terminal_run once with exactly echo $test_value. Then use terminal_read_result by command_id and reply with only the UUID."
        agent.run(a, path: path)
        wait("live command") { agent.proposal != nil || !agent.running }
        guard let run = agent.proposal, run.operation.action == .execute, run.operation.value == "echo $test_value"
        else {
            fatalError("Unexpected command or CLI failure")
        }
        agent.decide(run.id, .once)
        wait("live result") { agent.proposal != nil || !agent.running }
        guard let read = agent.proposal, read.operation.action == .result,
            read.operation.value == a.recent.last?.id?.uuidString
        else { fatalError("Unexpected result request") }
        agent.decide(read.id, .once)
        wait("live completion") { !agent.running || agent.proposal != nil }
        precondition(!agent.running && a.receipt == before + 1 && agent.entries.last?.text.contains(token) == true)
        print("PASS live", cli, "received only the approved synthetic result")
    }
    a.showAgent = false
    workspace.replace(first)
    wait("reattach") { workspace.runtimes[first]!.link.hasControl }
    precondition(workspace.saved.shells[first]!.terminalRecord?.secret == firstSecret)
    for id in [second, first] {
        let shell = workspace.saved.shells[id]!
        workspace.execute(.close(id))
        wait("stop") { shell.terminalRecord == nil }
    }
    window.close()
    print("PASS same session after remount and explicit stop")
}

@MainActor func libraryTests(root: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let source = root.appendingPathComponent("workspace.json")
    var legacy = SavedWorkspace()
    let first = legacy.layout.focus
    let second = Shell(
        name: "Server",
        remote: RemoteHost(
            id: "osa1-" + String(repeating: "a", count: 32),
            destination: "fixture", account: "sample", platform: "macOS", version: "1.8.0", providers: []),
        folder: "/srv", executable: "", bookmark: Data([0, 1, 2]))
    legacy.shells[second.id] = second
    legacy.layout.tree = .split(UUID(), true, 0.37, .pane(first), .pane(second.id))
    legacy.layout.focus = second.id
    legacy.layout.set(TerminalPaneState(terminal: second.id, profile: legacy.profiles[1].id, zoom: -2), for: second.id)
    var imported = ShellPalette.midnight
    imported.id = "Imported"
    legacy.imported = [imported]
    let bytes = try JSONEncoder().encode(legacy)
    try bytes.write(to: source)
    let firstLoad = Workspace(file: source)
    precondition(!firstLoad.loadFailed && firstLoad.saved.layout == legacy.layout)
    precondition(firstLoad.saved.shells == legacy.shells && firstLoad.saved.imported == legacy.imported)
    precondition(firstLoad.saved.profiles == legacy.profiles && firstLoad.runtimes.count == 2)
    let drawer = firstLoad.drawer!
    let a = try drawer.createTab(title: "Build")
    let b = try drawer.createTab(title: "Servers")
    let ref = NHDrawerResourceID("terminal", second.id)
    let owner = firstLoad.runtimes[second.id]
    for group in [a, b] {
        try drawer.linkResource(ref, to: group)
        try drawer.linkResource(ref, to: group)
        drawer.selectTab(group)
        try firstLoad.open(ref)
        precondition(firstLoad.runtimes[second.id] === owner && drawer.state.selectedTab.members == [ref])
    }
    let catalog = ThemeCatalog(
        source: ThemeSource(repository: "https://themes.invalid/sample", folder: "", revision: "1"),
        entries: [imported.id: .init(path: "Imported.itermcolors", palette: imported)], skipped: 0)
    var candidate = firstLoad.saved
    candidate.catalog = catalog
    try firstLoad.publish(candidate)
    candidate.catalog = ThemeCatalog(source: catalog.source, entries: [:], skipped: 0)
    do {
        try firstLoad.publish(candidate)
        preconditionFailure("An empty catalog replaced the offline collection")
    } catch { precondition(firstLoad.saved.catalog == catalog) }
    let again = Workspace(file: source)
    precondition(again.saved.catalog == catalog)
    print("PASS offline theme collection survives invalid replacement and relaunch")
    precondition(again.saved.layout == legacy.layout && again.saved.layouts.count == 1)
    precondition(again.drawer?.state.tabs.count == 3)
    let unchanged = try Data(contentsOf: source)
    precondition(unchanged == bytes)
    let newShell = Shell(name: "Dev", folder: root.path)
    try again.saveShell(newShell, original: nil)
    do {
        try firstLoad.saveShell(Shell(), original: nil)
        preconditionFailure("Stale library write succeeded")
    } catch { precondition(firstLoad.saved.layouts.count == 1) }
    let host = second.remote!
    try again.forget(host)
    precondition(
        again.saved.availableHosts.isEmpty && again.saved.shells[second.id]?.unavailableHost == host.destination)
    try again.remember(host)
    precondition(again.saved.shells[second.id] == second && again.saved.availableHosts == [host])
    try again.delete(newShell)
    precondition(again.saved.layouts.count == 1 && again.saved.shells[newShell.id] == nil)
    if let path = ProcessInfo.processInfo.environment["CARONTE_CAPTURE_DIR"] {
        try capture(workspace: again, path: path)
    }
    let library = root.appendingPathComponent("library.json")
    try Data("damaged".utf8).write(to: library)
    let failed = Workspace(file: source)
    let afterFailure = try Data(contentsOf: library)
    precondition(failed.loadFailed && failed.runtimes.isEmpty && afterFailure == Data("damaged".utf8))
    let empty = Workspace(file: root.appendingPathComponent("empty/workspace.json"))
    precondition(empty.saved.shells.isEmpty && empty.runtimes.isEmpty && !empty.loadFailed)
    let invalid = root.appendingPathComponent("invalid/workspace.json")
    try fm.createDirectory(at: invalid.deletingLastPathComponent(), withIntermediateDirectories: true)
    legacy.layout.tree = .split(UUID(), false, 1.5, .pane(first), .pane(second.id))
    try JSONEncoder().encode(legacy).write(to: invalid)
    precondition(Workspace(file: invalid).loadFailed)
    precondition(
        !fm.fileExists(atPath: invalid.deletingLastPathComponent().appendingPathComponent("library.json").path))
    print("PASS migration, profiles, bookmarks, groups, one runtime, stale writes, damaged and empty libraries")
}

@MainActor func capture(workspace: Workspace, path: String) throws {
    let providers = Providers()
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    func render<V: View>(_ view: V, _ name: String) throws {
        let content = NSHostingView(rootView: view.environmentObject(providers))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 990, height: 630),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = content
        window.orderFront(nil)
        content.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        content.displayIfNeeded()
        if name.hasPrefix("setup-") {
            func sample(_ view: NSView) -> TerminalView? {
                if let terminal = view as? TerminalView { return terminal }
                return view.subviews.lazy.compactMap(sample).first
            }
            guard let terminal = sample(content) else { throw CocoaError(.fileReadUnknown) }
            let transcript = String(decoding: terminal.getTerminal().getBufferAsData(), as: UTF8.self)
            precondition(transcript.contains("swift build"), "Missing sample transcript")
            terminal.needsDisplay = true
            terminal.displayIfNeeded()
        }
        guard let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        content.cacheDisplay(in: content.bounds, to: image)
        guard let data = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: directory.appendingPathComponent(name + ".png"))
        window.orderOut(nil)
    }
    for size in NHDragBarStyle.allCases {
        UserDefaults.standard.set(size.rawValue, forKey: "dragBarStyle")
        try render(Drawer(workspace: workspace, service: workspace.drawer!), "drawer-" + size.rawValue)
        try render(
            TerminalEditor(workspace: workspace, initial: Shell(name: "Development", folder: "~/Projects")),
            "setup-" + size.rawValue)
        try render(Preferences().environmentObject(workspace), "settings-" + size.rawValue)
    }
}

try MainActor.assumeIsolated { try run() }
