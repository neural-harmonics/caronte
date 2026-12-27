import SwiftUI
import TerminalKit
import SwiftTerm
@testable import SwiftTermApp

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
    let workspace = Workspace()
    precondition(!workspace.loadFailed && workspace.issue == nil)
    let providers = Providers()
    let first = workspace.saved.layout.focus
    workspace.saved.shells[first]?.executable = "/bin/bash"
    workspace.saved.shells[first]?.folder = home
    let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1000, height: 660),
                          styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: WorkspaceView(workspace: workspace).environmentObject(providers))
    window.makeKeyAndOrderFront(nil)
    func wait(_ label: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(label.hasPrefix("live") ? 100 : 15)
        while !condition() {
            precondition(Date() < deadline, label + " " + workspace.runtimes.values.map {
                $0.link.status + " " + $0.link.issue + " " + $0.link.agent.status
            }.joined(separator: " / "))
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
    }
    let a = workspace.active!
    wait("provider-free shell") { a.hasControl && a.promptReady }
    let firstSecret = workspace.saved.shells[first]!.terminalRecord!.secret
    a.view!.send(txt: "printf 'αβγ-%d\\n' 123\r")
    wait("unicode") { a.screenText.contains("αβγ-123") && a.promptReady }
    let preview = NSHostingView(rootView: LivePanePreview(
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
    workspace.saved.layout.set(TerminalPaneState(terminal: second, profile: workspace.saved.profiles[1].id), for: second)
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
        guard let proposal = agent.proposal, proposal.operation.value == "echo isolated" else { fatalError(agent.status) }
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
       let path = ProcessInfo.processInfo.environment["SWIFTTERM_LIVE_PATH"] {
        let token = UUID().uuidString
        a.view!.send(txt: "test_value=" + token + "\r")
        wait("test value") { a.promptReady && a.recent.last?.command.contains(token) == true }
        let agent = a.agent
        agent.endSession()
        agent.provider = cli
        let before = a.receipt
        agent.request = "Use terminal_run once with exactly echo $test_value. Then use terminal_read_result by command_id and reply with only the UUID."
        agent.run(a, path: path)
        wait("live command") { agent.proposal != nil || !agent.running }
        guard let run = agent.proposal, run.operation.action == .execute, run.operation.value == "echo $test_value" else {
            fatalError("Unexpected command or CLI failure")
        }
        agent.decide(run.id, .once)
        wait("live result") { agent.proposal != nil || !agent.running }
        guard let read = agent.proposal, read.operation.action == .result,
              read.operation.value == a.recent.last?.id?.uuidString else { fatalError("Unexpected result request") }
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

try MainActor.assumeIsolated { try run() }
