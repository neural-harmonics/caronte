import NHUI
import NHWindows
import SwiftUI
import TerminalKit

@MainActor final class CaronteDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: Workspace?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let workspace else { return .terminateNow }
        let live = workspace.saved.shells.values.filter { $0.terminalRecord != nil }
        guard !live.isEmpty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Leave shells running?"
        alert.informativeText = "End Sessions stops running work in Caronte."
        alert.addButton(withTitle: "Keep Running")
        alert.addButton(withTitle: "End Sessions").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .terminateNow
        case .alertSecondButtonReturn:
            guard live.allSatisfy({ workspace.runtimes[$0.id]?.link.hasControl == true }) else {
                workspace.issue = "Reconnect all running shells before ending sessions."
                workspace.controller.show()
                return .terminateCancel
            }
            Task {
                for shell in live {
                    guard let link = workspace.runtimes[shell.id]?.link, await link.stop(shell) else {
                        workspace.issue = "A shell could not be stopped. Review the remaining sessions."
                        sender.reply(toApplicationShouldTerminate: false)
                        return
                    }
                }
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        default: return .terminateCancel
        }
    }
}

extension Workspace {
    func detach(_ providers: Providers) {
        guard !detached else {
            terminalWindow?.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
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
        windows[id] = window
        let host = NSHostingView(rootView: DetachedTerminal(workspace: self, id: id).environmentObject(providers))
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
                    workspace.windows[id]?.performClose(nil)
                    do { try workspace.open(.init("layout", id)) } catch {
                        workspace.issue = error.localizedDescription
                    }
                    workspace.controller.show()
                }
                NHWindowActions(window: workspace.windows[id])
            }.padding(.horizontal, 12).modifier(NHBarHeight()).background(NHWindowDragRegion())
            WorkspaceView(workspace: workspace, layoutID: id)
        }.background(NHMaterialSurface(shape: Rectangle()))
            .preferredColorScheme(mode == "System" ? nil : mode == "Light" ? .light : .dark)
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
                guard let window = note.object as? NSWindow, window === workspace.windows[id] else { return }
                window.contentView = nil
                workspace.windows[id] = nil
            }
    }
}
