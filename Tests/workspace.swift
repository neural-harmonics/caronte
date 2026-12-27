import Carbon
import NHDrawer
import NHTerminalUI
import NHUI
import NHWindows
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
    let primary = DrawerShortcut {}
    let competing = DrawerShortcut {}
    precondition(primary.current == nil && competing.current == nil)
    let binding = NHShortcutBinding(
        keyCode: UInt16(kVK_F12), modifiers: UInt32(cmdKey | controlKey | optionKey | shiftKey))!
    primary.assign(binding)
    precondition(primary.current == binding)
    competing.assign(binding)
    precondition(competing.current == nil && !competing.problem.isEmpty && primary.current == binding)
    primary.assign(nil)
    competing.assign(binding)
    precondition(competing.current == binding && competing.problem.isEmpty)
    competing.assign(nil)
    print("PASS unassigned shortcut, registration conflict and recovery")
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
    // The cross-app test keeps Virgy's approval panel open. Exercise editor
    // key-window and resize gestures in the standalone desktop run only.
    if ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] == nil {
        workspace.editTerminal(workspace.saved.shells[first]!)
        let editor = workspace.editorWindow!
        wait("visible editor") { editor.isVisible && editor.contentView?.window === editor }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let start = editor.frame
        editor.setFrameOrigin(NSPoint(x: start.minX + 8, y: start.minY))
        func findGrip(_ view: NSView) -> NHResizeHandle.Grip? {
            if let handle = view as? NHResizeHandle.Grip { return handle }
            for child in view.subviews {
                if let grip = findGrip(child) { return grip }
            }
            return nil
        }
        let grip = findGrip(editor.contentView!)!
        let origin = grip.convert(NSPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: nil)
        func resizeEvent(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        let target = NSPoint(x: origin.x + 760 - start.width, y: origin.y + start.height - 480)
        grip.mouseDown(with: resizeEvent(.leftMouseDown, origin))
        grip.mouseDragged(with: resizeEvent(.leftMouseDragged, target))
        grip.mouseUp(with: resizeEvent(.leftMouseUp, target))
        let resized = editor.frame
        precondition(resized.size == NSSize(width: 760, height: 480) && resized.maxY == start.maxY)
        func dragHeight(_ view: NSView) -> CGFloat? {
            if view is NHWindowDragRegion.DragView { return view.bounds.height }
            for child in view.subviews {
                if let height = dragHeight(child) { return height }
            }
            return nil
        }
        let previousSize = UserDefaults.standard.string(forKey: "dragBarStyle")
        for size in [NHDragBarStyle.standard, .mini, .standard] {
            UserDefaults.standard.set(size.rawValue, forKey: "dragBarStyle")
            wait("live header " + size.rawValue) {
                guard let height = dragHeight(editor.contentView!) else { return false }
                return abs(height - size.height) < 1
            }
            precondition(editor.frame == resized && a.hasControl)
        }
        UserDefaults.standard.set(previousSize, forKey: "dragBarStyle")
        workspace.editTerminal()
        precondition(workspace.editorWindow === editor && editor.frame == resized)
        func closeUnchanged(_ window: NSWindow) {
            // Never hang unattended if a focus change spuriously dirties the form.
            let watchdog = Timer(timeInterval: 1, repeats: false) { _ in
                MainActor.assumeIsolated {
                    if NSApp.modalWindow != nil { NSApp.abortModal() }
                }
            }
            RunLoop.main.add(watchdog, forMode: .common)
            defer { watchdog.invalidate() }
            window.performClose(nil)
        }
        closeUnchanged(editor)
        wait("clean editor close") { workspace.editorWindow == nil }
        precondition(workspace.saved.shells[first]?.terminalRecord?.secret == firstSecret)
        workspace.editTerminal(workspace.saved.shells[first]!)
        let reopened = workspace.editorWindow!
        wait("reopened editor") { reopened.isVisible && reopened.contentView?.window === reopened }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(reopened !== editor && reopened.frame == resized, "Expected \(resized), restored \(reopened.frame)")
        closeUnchanged(reopened)
        wait("reopened editor closed") { workspace.editorWindow == nil }
        print("PASS live Standard and Mini bars, editor move, resize, refocus, close and frame restoration")
    }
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
    workspace.execute(workspace.confirmation(.close, for: separate.id)!)
    wait("independent shell exit") { separate.terminalRecord == nil }
    workspace.terminalWindow?.performClose(nil)
    try workspace.delete(separate)
    try workspace.dock(.init("terminal", first))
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
    workspace.split(beside: first, right: true, profile: workspace.saved.profiles[1].id)
    let second = workspace.saved.layout.focus
    let b = workspace.active!
    wait("split") { b.hasControl && b.promptReady && a.view?.window === window }
    precondition(workspace.saved.layout.state(second).profile == workspace.saved.profiles[1].id)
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
        if name == "Claude", let folder = ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] {
            let root = URL(fileURLWithPath: folder)
            let foreign = root.appendingPathComponent("virgy")
            try proposal.id.uuidString.write(
                to: root.appendingPathComponent("caronte"), atomically: true, encoding: .utf8)
            wait("live peer approval") { FileManager.default.fileExists(atPath: foreign.path) }
            let other = UUID(uuidString: try String(contentsOf: foreign, encoding: .utf8))!
            let before = a.receipt
            agent.decide(other, .session)
            precondition(other != proposal.id && agent.proposal?.id == proposal.id)
            precondition(agent.permissions.isEmpty && before == a.receipt)
            if let path = ProcessInfo.processInfo.environment["NH_APPROVAL_CAPTURE"] {
                for link in [a, b] { try link.view?.setUseMetal(false) }
                RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                let content = window.contentView!
                let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
                content.cacheDisplay(in: content.bounds, to: rep)
                let context = NSGraphicsContext(bitmapImageRep: rep)!
                for link in [a, b] {
                    guard let terminal = link.view else { throw CocoaError(.fileReadUnknown) }
                    let rect = terminal.convert(terminal.bounds, to: content)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = context
                    context.cgContext.saveGState()
                    context.cgContext.translateBy(x: rect.minX, y: content.isFlipped ? content.bounds.height - rect.maxY : rect.minY)
                    context.cgContext.clip(to: terminal.bounds)
                    terminal.nativeBackgroundColor.setFill()
                    terminal.bounds.fill()
                    context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
                    terminal.draw(terminal.bounds)
                    context.cgContext.endTransparencyLayer()
                    context.cgContext.restoreGState()
                    NSGraphicsContext.restoreGraphicsState()
                }
                let url = URL(fileURLWithPath: path).appendingPathComponent("caronte-approval.png")
                try rep.representation(using: .png, properties: [:])!.write(to: url)
            }
            try Data().write(to: root.appendingPathComponent("caronte-checked"))
            wait("live peer verified") {
                FileManager.default.fileExists(atPath: root.appendingPathComponent("virgy-checked").path)
            }
            print("PASS Caronte rejected Virgy approval while both requests were pending")
        }
        agent.request = "Keep my draft while docking."
        workspace.detach(providers)
        wait("pending approval in detached window") {
            workspace.detached && a.view?.window === workspace.terminalWindow
                && b.view?.window === workspace.terminalWindow
        }
        precondition(a.agent === agent && agent.proposal?.id == proposal.id)
        workspace.terminalWindow?.performClose(nil)
        try workspace.open(.init("terminal", first))
        wait("pending approval after docking") { a.view?.window === window && b.view?.window === window }
        precondition(agent.request == "Keep my draft while docking." && agent.proposal?.id == proposal.id)
        precondition(workspace.saved.shells[first]?.terminalRecord?.secret == firstSecret)
        print("PASS", name, "approval identity, draft and running split survive detach and dock")
        workspace.saved.layout.focus = second
        b.agent.decide(proposal.id, .session)
        precondition(agent.proposal?.id == proposal.id && b.agent.permissions.isEmpty)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let receipt = a.receipt
        agent.decide(proposal.id, .session)
        wait("next decision after docking") { agent.proposal != nil || !agent.running }
        if let revised = agent.proposal, revised.permission == .execute {
            precondition(revised.id != proposal.id && revised.operation.value == proposal.operation.value)
            precondition(a.receipt == receipt && !agent.permissions.contains(.execute))
            agent.decide(revised.id, .once)
        }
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
    let outdated = workspace.confirmation(.close, for: first)!
    workspace.replace(first)
    wait("reattach") { workspace.runtimes[first]!.link.hasControl }
    precondition(workspace.saved.shells[first]!.terminalRecord?.secret == firstSecret)
    precondition(workspace.currentLink(for: outdated) == nil)
    workspace.execute(outdated)
    wait("stale confirmation refused") { workspace.issue?.contains("shell changed") == true }
    workspace.issue = nil
    precondition(workspace.saved.shells[first]?.terminalRecord?.secret == firstSecret)
    print("PASS a stale confirmation cannot end a remounted shell")
    let delegate = CaronteDelegate()
    workspace.saved.shelf = true
    wait("shelf") { workspace.runtimes[first]?.view?.window == nil }
    let background = Shell(name: "Background", folder: home, executable: "/bin/bash")
    try workspace.saveShell(background, original: nil)
    workspace.saved.shelf = true
    workspace.startInBackground(background)
    workspace.startInBackground(background)
    let hidden = workspace.runtimes[background.id]!
    wait("background prompt") { hidden.link.hasControl && hidden.link.promptReady }
    precondition(hidden.view?.window == nil && workspace.saved.shelf == true)
    let identity = background.terminalRecord!.secret
    try workspace.open(.init("terminal", background.id))
    wait("foreground mount") { hidden.view?.window === window }
    precondition(background.terminalRecord?.secret == identity && workspace.runtimes[background.id] === hidden)
    print("PASS repeated background Start and Open preserve one runtime, emulator and shell")
    let requests = [second, first, background.id].map { workspace.confirmation(.close, for: $0)! }
    var answer: Bool?
    func choose(_ choice: NSApplication.ModalResponse) -> NSApplication.TerminateReply {
        delegate.resolve(choice, workspace: workspace, requests: requests) { answer = $0 }
    }
    precondition(choose(.alertThirdButtonReturn) == .terminateCancel)
    precondition(choose(.alertFirstButtonReturn) == .terminateNow)
    precondition(answer == nil && requests.allSatisfy { workspace.currentLink(for: $0)?.hasControl == true })
    precondition(choose(.alertSecondButtonReturn) == .terminateLater)
    wait("quit reply") { answer != nil }
    precondition(answer == true && requests.allSatisfy { $0.shell.terminalRecord == nil })
    print("PASS Cancel and Keep Running preserve all shells, End Sessions awaits all exits")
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
        remote: try SSHHost("fixture"),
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
    try again.finishEditing(newShell, original: nil, existing: false, group: a)
    let another = Shell(name: "Another", folder: root.path, startupCommand: "echo different")
    precondition(again.matchingShell(another) == newShell)
    let stable = again.runtimes[newShell.id]
    again.drawer!.selectTab(b)
    try again.finishEditing(newShell, original: nil, existing: true, group: a)
    try again.finishEditing(newShell, original: nil, existing: false, group: a)
    let key = NHDrawerResourceID("terminal", newShell.id)
    precondition(again.drawer!.state.tabs.first { $0.id == a }!.members == [ref, key])
    precondition(again.drawer!.state.tabs.first { $0.id == b }!.members == [ref])
    var changed = newShell
    changed.name = "Updated"
    try again.finishEditing(changed, original: newShell, existing: false, group: nil)
    do {
        var stale = newShell
        stale.name = "Stale"
        try again.saveShell(stale, original: newShell)
        preconditionFailure("Stale editor overwrote saved changes")
    } catch { precondition(again.saved.shells[newShell.id] == changed) }
    precondition(again.runtimes[newShell.id] === stable)
    precondition(Workspace(file: source).saved.shells[newShell.id] == changed)
    try again.saveShell(newShell, original: changed)
    print("PASS duplicate with a different startup command, original group, retry, stale edit and relaunch")
    do {
        try firstLoad.saveShell(Shell(), original: nil)
        preconditionFailure("Stale library write succeeded")
    } catch { precondition(firstLoad.saved.layouts.count == 1) }
    let host = second.remote!
    precondition(second.remoteHost == nil && second.directSSH?.destination == "fixture")
    let originalHost = RemoteHost(
        id: "osa1-" + String(repeating: "a", count: 32), destination: "old",
        account: "sample", platform: "macOS", version: "1.8.0", providers: [])
    let decoded = try JSONDecoder().decode(SSHHost.self, from: JSONEncoder().encode(originalHost))
    precondition(decoded.id == originalHost.id && decoded.destination == originalHost.destination)
    print("PASS legacy host identity maps to direct SSH only")
    try again.forget(host)
    precondition(
        again.saved.availableHosts.isEmpty && again.saved.shells[second.id]?.unavailableHost == host.destination)
    try again.remember(host)
    precondition(again.saved.shells[second.id] == second && again.saved.availableHosts == [host])
    let shelf = Drawer(workspace: again, service: again.drawer!)
    for query in ["fixture", "/srv", "Servers", "Server"] {
        again.drawer!.search(query)
        precondition(shelf.results.contains(ref))
    }
    precondition(shelf.results.first == ref)
    again.drawer!.search("")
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
    func render<V: View>(_ view: V, _ name: String, width: CGFloat = 990, height: CGFloat = 630) throws {
        let content = NSHostingView(rootView: view.environmentObject(providers))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = content
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        window.setContentSize(CGSize(width: width, height: height))
        content.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        content.displayIfNeeded()
        guard let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        content.cacheDisplay(in: content.bounds, to: image)
        if name.hasPrefix("setup-") {
            func sample(_ view: NSView) -> TerminalView? {
                if let terminal = view as? TerminalView { return terminal }
                return view.subviews.lazy.compactMap(sample).first
            }
            guard let terminal = sample(content) else { throw CocoaError(.fileReadUnknown) }
            let transcript = String(decoding: terminal.getTerminal().getBufferAsData(), as: UTF8.self)
            precondition(transcript.contains("swift build"), "Missing sample transcript")
            // SwiftTerm's transparent backing layer needs its own drawing pass.
            let rect = terminal.convert(terminal.bounds, to: content)
            let context = NSGraphicsContext(bitmapImageRep: image)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.cgContext.saveGState()
            context.cgContext.translateBy(
                x: rect.minX, y: content.isFlipped ? content.bounds.height - rect.maxY : rect.minY)
            context.cgContext.clip(to: terminal.visibleRect)
            terminal.nativeBackgroundColor.setFill()
            terminal.bounds.fill()
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            terminal.draw(terminal.bounds)
            context.cgContext.endTransparencyLayer()
            for child in terminal.subviews where !child.isHidden && child.frame == terminal.caretFrame {
                context.cgContext.translateBy(x: child.frame.minX, y: child.frame.minY)
                child.layer?.draw(in: context.cgContext)
            }
            context.cgContext.restoreGState()
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let data = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: directory.appendingPathComponent(name + ".png"))
        window.orderOut(nil)
    }
    let comparison = Workspace(
        file: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("comparison/workspace.json"))
    for name in ["Development", "Monitoring", "Research"].reversed() {
        try comparison.saveShell(Shell(name: name, folder: "/Projects/" + name, executable: "/bin/bash"), original: nil)
    }
    comparison.saved.shelf = true
    UserDefaults.standard.set("Graphite", forKey: "theme")
    UserDefaults.standard.set("Dark", forKey: "mode")
    UserDefaults.standard.set("Dark", forKey: "surfaceTreatment")
    for size in NHDragBarStyle.allCases {
        UserDefaults.standard.set(size.rawValue, forKey: "dragBarStyle")
        for layout in NHDrawerPresentation.allCases {
            UserDefaults.standard.set(layout.rawValue, forKey: "drawerPresentation")
            let side = layout == .left || layout == .right
            try render(
                Drawer(workspace: comparison, service: comparison.drawer!).environment(\.colorScheme, .dark),
                "drawer-" + size.rawValue + "-" + layout.rawValue, width: side ? 620 : 1040, height: side ? 880 : 620)
        }
        UserDefaults.standard.set("Center", forKey: "drawerPresentation")
        try render(
            TerminalEditor(workspace: workspace, initial: Shell(name: "Development", folder: "~/Projects")),
            "setup-" + size.rawValue)
        try render(Drawer(workspace: workspace, service: workspace.drawer!), "groups-" + size.rawValue)
        try render(
            NHSettingsWindow(title: "Settings", identity: "fixture.settings") {
                Preferences().environmentObject(workspace)
            }, "settings-" + size.rawValue)
    }
}

try MainActor.assumeIsolated { try run() }
