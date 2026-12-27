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
        let live = workspace.saved.shells.values.filter { $0.terminalRecord != nil }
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

    func resolve(
        _ choice: NSApplication.ModalResponse, workspace: Workspace, requests: [Workspace.Confirmation],
        reply: @escaping (Bool) -> Void
    ) -> NSApplication.TerminateReply {
        switch choice {
        case .alertFirstButtonReturn: return .terminateNow
        case .alertSecondButtonReturn:
            let live = workspace.saved.shells.values.filter { $0.terminalRecord != nil }
            guard requests.count == live.count, Set(requests.map { $0.shell.id }) == Set(live.map(\.id)),
                requests.allSatisfy({
                    $0.record != nil && workspace.currentLink(for: $0)?.hasControl == true
                })
            else {
                workspace.issue = "Reconnect all running shells before ending sessions."
                workspace.controller.show()
                return .terminateCancel
            }
            Task {
                for request in requests {
                    guard let link = workspace.currentLink(for: request), await link.stop(request.shell)
                    else {
                        workspace.issue = "A shell could not be stopped. Review the remaining sessions."
                        reply(false)
                        return
                    }
                }
                let finished = workspace.saved.shells.values.allSatisfy { $0.terminalRecord == nil }
                if !finished { workspace.issue = "A new session started. Review it before quitting." }
                reply(finished)
            }
            return .terminateLater
        default: return .terminateCancel
        }
    }
}

private final class LayoutWindow: NSWindow, NSWindowDelegate {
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
        let owner = resource.kind == "layout" ? resource.id : saved.owner(of: resource.id)?.id
        guard let owner, let window = windows[owner] else { throw NHDrawerError.unavailable }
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
        window.nhRestorePlacement(
            creating ? "Caronte.new" : "Caronte.edit." + shell.id.uuidString,
            minimum: CGSize(width: 560, height: 420), origin: controller.window?.screen, protectsUserFrame: true)
        window.request = NHEditorCloseRequest()
        window.delegate = window
        window.didClose = { [weak self] in self?.editorWindow = nil }
        editorWindow = window
        let host = NSHostingView(rootView: TerminalEditor(workspace: self, initial: shell, request: window.request))
        host.safeAreaRegions = []
        host.sizingOptions = []
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
    }

    func detach(_ providers: Providers) {
        guard !detached else {
            terminalWindow?.makeKeyAndOrderFront(nil)
            return
        }
        let window = LayoutWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
        )
        window.title = saved.layout.name
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 580, height: 420)
        let name = "Caronte.layout." + saved.layout.id.uuidString
        window.nhRestorePlacement(
            name, minimum: window.minSize, origin: controller.window?.screen, protectsUserFrame: true)
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = true
        }
        let id = saved.layout.id
        window.animationBehavior = .none
        window.didClose = { [weak self, weak window] in
            guard let self, self.windows[id] === window else { return }
            self.windows[id] = nil
            if self.saved.layout.id == id { self.drawerMount = UUID() }
        }
        windows[id] = window
        let host = NSHostingView(
            rootView: DetachedTerminal(workspace: self, id: id).environmentObject(providers))
        host.safeAreaRegions = []
        host.sizingOptions = []
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
    }
}

private struct DetachedTerminal: View {
    @ObservedObject var workspace: Workspace
    let id: UUID
    @AppStorage("appearance") private var mode = "System"
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(workspace.saved[layout: id]?.name ?? "Terminal").font(.headline).lineLimit(1)
                Spacer()
                Button("Dock") {
                    do { try workspace.dock(.init("layout", id)) } catch {
                        workspace.issue = error.localizedDescription
                    }
                }
                NHWindowActions(window: workspace.windows[id])
            }.nhDragBar()
            WorkspaceView(workspace: workspace, layoutID: id)
        }.background(NHMaterialSurface(shape: Rectangle()))
            .preferredColorScheme(mode == "System" ? nil : mode == "Light" ? .light : .dark)
    }
}
