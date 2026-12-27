import SwiftUI
import TerminalKit

@MainActor final class Providers: ObservableObject {
    @Published private(set) var paths: [String: String] = [:]
    @Published var preferred = UserDefaults.standard.dictionary(forKey: "providerPaths") as? [String: String] ?? [:]
    func refresh() async {
        let overrides = preferred
        let found = await Task.detached {
            var paths = [String: String]()
            for name in ProviderRegistry.shared.names {
                paths[name] = ProviderDiscovery.locate(name, previousPath: overrides[name])
            }
            return paths
        }.value
        guard !Task.isCancelled, preferred == overrides else { return }
        UserDefaults.standard.set(overrides, forKey: "providerPaths")
        paths = found
    }
}

struct AgentOptions: View {
    @EnvironmentObject var providers: Providers
    @ObservedObject var agent: TerminalAgent
    @State private var models: [ModelOption] = []
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Provider", selection: $agent.provider) {
                ForEach(agent.registry.names, id: \.self) { Text($0) }
            }
            Picker("Model", selection: $agent.modelID) {
                Text("Provider default").tag("")
                if !agent.modelID.isEmpty && !models.contains(where: { $0.id == agent.modelID }) {
                    Text(agent.modelID).tag(agent.modelID)
                }
                ForEach(models.filter { !$0.id.isEmpty }) { Text($0.name).tag($0.id) }
            }.onChange(of: agent.modelID) { _, _ in agent.effort = nil }
            let chosen = models.first { $0.id == agent.modelID } ?? models.first { $0.isDefault }
            Picker("Effort", selection: $agent.effort) {
                Text("Automatic").tag(nil as String?)
                ForEach(chosen?.efforts ?? [], id: \.self) { Text($0.capitalized).tag(Optional($0)) }
            }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            Text("Changing providers clears this pane’s conversation and permissions.").font(.caption)
        }
        .padding().frame(width: 340)
        .task(id: [agent.provider, providers.paths[agent.provider] ?? ""]) {
            models = []
            guard let path = providers.paths[agent.provider], let adapter = agent.registry.find(agent.provider) else {
                message = "Choose the installed CLI in Settings."
                return
            }
            message = "Loading models…"
            let worker = Task.detached {
                let child = Process()
                child.executableURL = URL(fileURLWithPath: path)
                child.arguments = adapter.catalogArguments
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = (path as NSString).deletingLastPathComponent + ":" + (env["PATH"] ?? "/usr/bin:/bin")
                child.environment = env
                return try CatalogClient.load(adapter, process: child, timeout: 20)
            }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                try Task.checkCancellation()
                models = result
                message = ""
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }
}
