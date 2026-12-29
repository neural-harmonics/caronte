import NHDrawer
import NHUI
import NHWindows
import SwiftUI
import TerminalKit

@MainActor final class CaronteDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: Workspace?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let workspace else { return .terminateNow }
        if let editor = workspace.editorWindow {
            editor.makeKeyAndOrderFront(nil)
            editor.performClose(nil)
            if workspace.editorWindow != nil { return .terminateCancel }
        }
        guard workspace.endingTerminals.isEmpty else { return .terminateCancel }
        let live = workspace.quitTargets
        guard !live.isEmpty else { return .terminateNow }
        let requests = live.compactMap { workspace.confirmation(.close, for: $0.id) }
        let alert = NSAlert()
        alert.messageText = "Leave shells running?"
        alert.informativeText = "End Sessions stops running work in Caronte."
        alert.addButton(withTitle: "Keep Running")
        alert.addButton(withTitle: "End Sessions").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        return resolve(alert.runModal(), workspace: workspace, requests: requests) {
            sender.reply(toApplicationShouldTerminate: $0)
        }
    }

    struct QuitFailure {
        let beganStopping: Bool
        let details: [String]
    }

    enum Recovery { case cancel, keepRunning, retry }

    private func recovery(for failure: QuitFailure) -> Recovery {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Unable to end all sessions"
        let summary = failure.beganStopping
            ? "Some shells may have stopped. Review the remaining sessions before quitting."
            : "Caronte hasn’t stopped any shells. Check these terminals and retry."
        alert.informativeText = summary + "\n\n" + failure.details.joined(separator: "\n")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Keep Running & Quit")
        if !failure.beganStopping { alert.addButton(withTitle: "Retry").hasDestructiveAction = true }
        switch alert.runModal() {
        case .alertSecondButtonReturn: return .keepRunning
        case .alertThirdButtonReturn: return .retry
        default: return .cancel
        }
    }

    func resolve(
        _ choice: NSApplication.ModalResponse, workspace: Workspace, requests: [Workspace.Confirmation],
        recover: ((QuitFailure) -> Recovery)? = nil, reply: @escaping (Bool) -> Void
    ) -> NSApplication.TerminateReply {
        switch choice {
        case .alertFirstButtonReturn: return .terminateNow
        case .alertSecondButtonReturn:
            Task {
                while let failure = await workspace.endSessions(requests) {
                    switch recover?(failure) ?? recovery(for: failure) {
                    case .cancel:
                        reply(false)
                        return
                    case .keepRunning:
                        reply(true)
                        return
                    case .retry: continue
                    }
                }
                reply(true)
            }
            return .terminateLater
        default: return .terminateCancel
        }
    }
}

extension Workspace {
    var quitTargets: [Shell] { sessionTargets(in: nil) }

    // An idle preview can occupy the last cooperative worker until its shell exits.
    // Quit must be able to probe that shell before it can ask the daemon to exit.
    private static let quitProbeQueue = DispatchQueue(label: "caronte.quit-probe", qos: .userInitiated)

    private static func daemonIsRunning(_ record: TerminalRecord) async -> Bool {
        await withCheckedContinuation { reply in
            let probe = DispatchWorkItem {
                do {
                    let client = try TerminalClient(record, statusOnly: true)
                    try client.setReadTimeout(seconds: 2)
                    let state = try client.receive()
                    reply.resume(returning: state.kind == "snapshot" && state.status == "Running")
                } catch {
                    reply.resume(returning: false)
                }
            }
            quitProbeQueue.async(execute: probe)
        }
    }

    func sessionTargets(in terminal: UUID?) -> [Shell] {
        saved.layouts.filter { terminal == nil || $0.terminalID == terminal }
            .flatMap { $0.tree.terminals }.compactMap(saved.paneShell).filter { needsSessionCheck($0) }
    }

    // Only the processes covered by the original confirmation may be stopped, even on Retry.
    func endSessions(_ requests: [Confirmation], in terminal: UUID? = nil) async -> CaronteDelegate.QuitFailure? {
        var temporary = [ShellConnection]()
        defer { temporary.forEach { $0.disconnect() } }
        var ready = [UUID: ShellConnection]()
        var problems = [UUID: String]()
        let confirmed = Set(requests.map { $0.shell.id })

        for request in requests {
            let shell = request.shell
            guard needsSessionCheck(shell) else { continue }
            guard let record = request.record else {
                problems[shell.id] = "No readable session record. Cancel and check the terminal."
                continue
            }
            guard let pane = currentLink(for: request) else {
                problems[shell.id] = "Session changed. Review the terminal and try again."
                continue
            }
            guard record.remote == nil else {
                problems[shell.id] = "End this legacy SSH session in its original app."
                continue
            }
            // A pane still connecting must finish its own claim. Never compete with it.
            let link: ShellConnection
            if pane.hasControl || (runtimes[shell.id]?.task != nil && ["Starting", "Connecting"].contains(pane.status)) {
                link = pane
            } else {
                link = ShellConnection()
                temporary.append(link)
                await link.connect(shell, existingOnly: true)
            }
            do {
                try await link.waitForControl()
                ready[shell.id] = link
            } catch {
                problems[shell.id] = error.localizedDescription
            }
        }

        // A cached Running status alone does not prove the daemon still responds.
        for request in requests where ready[request.shell.id] != nil {
            guard let record = request.record else { continue }
            if !(await Self.daemonIsRunning(record)) {
                problems[request.shell.id] = "Session daemon unavailable."
            }
        }

        func verified(_ request: Confirmation) -> ShellConnection? {
            guard let pane = currentLink(for: request), let link = ready[request.shell.id],
                (link === pane || !pane.hasControl), link.canAutomate else { return nil }
            return link
        }

        // Shells may exit naturally during the prompt, reconnection, or a retry.
        for request in requests {
            let id = request.shell.id
            if !needsSessionCheck(request.shell) {
                problems[id] = nil
            } else if verified(request) == nil && problems[id] == nil {
                problems[id] = "Session changed or control was lost. Cancel and review it."
            }
        }
        for shell in sessionTargets(in: terminal) where !confirmed.contains(shell.id) {
            problems[shell.id] = "New session. Review the terminal and try again."
        }
        if !problems.isEmpty {
            let details = problems.map { id, reason in
                let title = saved.paneShell(id)?.title ?? requests.first { $0.shell.id == id }?.shell.title ?? "Terminal"
                return title + " (" + id.uuidString.prefix(6) + ") — " + reason
            }
            return .init(beganStopping: false, details: details.sorted())
        }

        for request in requests {
            guard needsSessionCheck(request.shell) else { continue }
            guard let link = verified(request), await link.stop(request.shell) else {
                if !needsSessionCheck(request.shell) { continue }
                break
            }
        }
        let remaining = sessionTargets(in: terminal)
        guard !remaining.isEmpty else { return nil }
        return .init(beganStopping: true, details: remaining.map {
            $0.title + " (" + $0.id.uuidString.prefix(6) + ") — still running or unconfirmed"
        }.sorted())
    }
}

private final class LayoutWindow: NSWindow, NSWindowDelegate {
    weak var drawerWindow: NSWindow?

    override func becomeKey() {
        super.becomeKey()
        if let drawerWindow, drawerWindow.level == .floating {
            level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        }
    }

    override func resignKey() {
        super.resignKey()
        if drawerWindow != nil { level = .normal }
    }

    var request: NHEditorCloseRequest?
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let request else { return true }
        request.handler?()
        return false
    }

    var didClose: (() -> Void)?
    override func close() {
        request?.handler = nil
        request = nil
        super.close()
        contentView = nil
        didClose?()
        didClose = nil
    }
}

extension Workspace {
    func dock(_ resource: NHDrawerResourceID) throws {
        let owner = try resolve(resource).id
        guard let window = windows[owner] else { throw NHDrawerError.unavailable }
        guard window.attachedSheet == nil else {
            foreground(window, layoutID: owner)
            return
        }
        window.performClose(nil)
        try open(resource)
        controller.show()
    }

    func editTerminal(_ shell: Shell = Shell()) {
        guard !loadFailed else { return }
        if let editorWindow {
            if editorWindow.isMiniaturized { editorWindow.deminiaturize(nil) }
            editorWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = LayoutWindow(
            contentRect: NSRect(x: 0, y: 0, width: 950, height: 550),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        let creating = saved.shells[shell.id] == nil
        window.title = creating ? "New Terminal" : "Edit Terminal"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isReleasedWhenClosed = false
        window.request = NHEditorCloseRequest()
        window.delegate = window
        window.didClose = { [weak self] in self?.editorWindow = nil }
        editorWindow = window
        let host = NSHostingView(rootView: TerminalEditor(workspace: self, initial: shell, request: window.request))
        host.safeAreaRegions = []
        host.sizingOptions = []
        let container = NSView(frame: window.contentRect(forFrameRect: window.frame))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        window.contentView = container
        window.nhRestorePlacement(
            creating ? "Caronte.new" : "Caronte.edit." + shell.id.uuidString,
            minimum: CGSize(width: 560, height: 420), origin: controller.window?.screen, protectsUserFrame: true)
        window.makeKeyAndOrderFront(nil)
    }

    func foreground(_ window: NSWindow, layoutID: UUID) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        if !NSApp.isActive { window.orderFrontRegardless() }
        window.contentView?.layoutSubtreeIfNeeded()
        if window.attachedSheet == nil, let focus = saved[layout: layoutID]?.focus,
            let view = runtimes[focus]?.view, view.window === window {
            window.makeFirstResponder(view)
        }
    }

    func detach(_ resource: NHDrawerResourceID, providers: Providers) throws {
        detach(providers, layout: try resolve(resource))
    }

    func detach(_ providers: Providers, layout: TerminalLayout? = nil) {
        let layout = layout ?? saved.layout
        let id = layout.id
        if let window = windows[id] {
            foreground(window, layoutID: id)
            return
        }
        let window = LayoutWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
        )
        window.drawerWindow = controller.window
        window.title = layout.name
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = true
        }
        window.animationBehavior = .none
        window.didClose = { [weak self, weak window] in
            guard let self, self.windows[id] === window else { return }
            if self.saved.layout.id == id && self.saved.shelf != true { self.saved.shelf = true }
            self.windows[id] = nil
            if self.saved.layout.id == id { self.drawerMount = UUID() }
        }
        windows[id] = window
        let host = NSHostingView(
            rootView: DetachedTerminal(workspace: self, id: id).environmentObject(providers))
        host.safeAreaRegions = []
        // Let AppKit own the restored frame while SwiftUI measures the remounted terminal.
        host.sizingOptions = []
        let container = NSView(frame: window.contentRect(forFrameRect: window.frame))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        window.contentView = container
        window.nhRestorePlacement(
            "Caronte.layout." + id.uuidString, minimum: CGSize(width: 580, height: 420),
            origin: controller.window?.screen, protectsUserFrame: true)
        foreground(window, layoutID: id)
    }
}

private struct DetachedTerminal: View {
    @ObservedObject var workspace: Workspace
    let id: UUID
    @AppStorage("appearance") private var mode = "System"
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                NHToolbarButton(title: "Dock terminal", symbol: "arrow.down.left.square") {
                    do { try workspace.dock(.init("layout", id)) } catch {
                        workspace.issue = error.localizedDescription
                    }
                }
                if let layout = workspace.saved[layout: id] {
                    Text(layout.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    TerminalControls(workspace: workspace, layout: layout)
                }
                NHWindowActions(window: workspace.windows[id])
            }.nhDragBar()
            WorkspaceView(workspace: workspace, layoutID: id)
        }.frame(minWidth: 580, minHeight: 420)
            .background(NHMaterialSurface(shape: Rectangle()))
            .preferredColorScheme(mode == "System" ? nil : mode == "Light" ? .light : .dark)
    }
}
