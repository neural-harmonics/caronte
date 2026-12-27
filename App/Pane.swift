import SwiftUI
import TerminalKit

struct Pane: View {
    @EnvironmentObject var providers: Providers
    @ObservedObject var workspace: Workspace
    let shell: Shell
    let runtime: PaneRuntime
    @ObservedObject var link: ShellConnection
    @Environment(\.openSettings) private var openSettings
    private var id: UUID { shell.id }
    private var selected: Bool { workspace.saved.layout.focus == id }
    private var style: PaneStyle { workspace.saved.style(id) }

    var body: some View {
        GeometryReader { bounds in
            VStack(spacing: 0) {
                header
                if !link.issue.isEmpty {
                    Text(link.issue).font(.caption).foregroundStyle(.red).textSelection(.enabled).padding(6)
                }
                if link.status.hasPrefix("Finished") || link.status == "Disconnected" || link.status == "Error" {
                    ContentUnavailableView {
                        Label(link.status, systemImage: "terminal")
                    } actions: {
                        Button(link.status.hasPrefix("Finished") ? "Open Shell" : "Reconnect") { workspace.replace(id) }
                    }
                } else {
                    surface
                }
                if link.showAgent {
                    TerminalAgentBar(link: link, maximum: max(130, bounds.size.height - 95),
                        runsStartupCommand: shell.startupCommand != nil,
                        path: { providers.paths[$0] },
                        options: { AnyView(AgentOptions(agent: link.agent).environmentObject(providers)) },
                        restart: { offer in Task { await link.restart(shell, agentOffer: offer) } }).panel
                }
            }
            .overlay { Rectangle().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1).allowsHitTesting(false) }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: shell.remote == nil ? "terminal" : "network")
            Text(link.activity.directory ?? shell.folder).lineLimit(1).truncationMode(.head)
            Spacer(minLength: 2)
            if link.status != "Running" { Text(link.status).foregroundStyle(.secondary) }
            Menu {
                ForEach(workspace.saved.profiles) { profile in
                    Button {
                        var state = workspace.saved.layout.state(id)
                        state.profile = profile.id
                        workspace.saved.layout.set(state, for: id)
                    } label: {
                        if profile.id == style.profile.id { Label(profile.name, systemImage: "checkmark") }
                        else { Text(profile.name) }
                    }
                }
                Divider()
                Button("Edit Profiles…") { openSettings() }
            } label: { Text(style.profile.name) }.fixedSize()
            Menu {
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
                Button("Restart Shell…") { workspace.confirm = .restart(id) }.disabled(!link.hasControl)
                Button("End Shell…", role: .destructive) { workspace.confirm = .close(id) }
            } label: { Image(systemName: "ellipsis.circle") }.menuIndicator(.hidden).fixedSize()
        }
        .font(.callout).menuStyle(.borderlessButton).padding(.horizontal, 10).frame(height: 32)
        .background(.bar).contentShape(Rectangle()).onTapGesture { focus() }
    }

    private func focus() {
        if !selected { workspace.saved.layout.focus = id }
        if let view = runtime.view { view.window?.makeFirstResponder(view) }
    }

    private var surface: some View {
        let id = shell.id
        let settings = openSettings
        return ShellSurface(link: link, points: style.profile.points, zoom: { [weak workspace] delta in
            guard let workspace else { return }
            var state = workspace.saved.layout.state(id)
            state.zoom = delta == 0 ? 0 : min(40, max(-40, state.zoom + delta))
            workspace.saved.layout.set(state, for: id)
        }, close: { [weak workspace] in workspace?.confirm = .close(id) },
        attached: { [weak workspace, weak runtime] view in
            DispatchQueue.main.async { [weak view] in
                guard let runtime, let view else { return }
                workspace?.mount(id, runtime, view: view)
            }
        }, wantsFocus: selected, focused: { [weak workspace] in
            if workspace?.saved.layout.focus != id { workspace?.saved.layout.focus = id }
        }, paneAction: { [weak workspace, weak link] action in
            switch action {
            case .split(let right): workspace?.split(beside: id, right: right)
            case .closeSplit: workspace?.confirm = .close(id)
            case .focus(let key): workspace?.focus(id, arrow: key)
            case .agent: link?.toggleAgent()
            case .settings: settings()
            case .saveLayout: break
            }
        }, runtime: runtime, style: style)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay { TerminalFindBar(find: link.finder) }
    }
}
