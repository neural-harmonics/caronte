import NHTerminalUI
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
    @State private var models: [ModelOption]?
    @State private var message: String?
    @State private var refresh = UUID()

    var body: some View {
        NHTerminalAgentOptions(
            agent: agent, models: models, error: message, available: providers.paths[agent.provider] != nil
        ) {
            refresh = UUID()
        }
        .task(id: [agent.provider, providers.paths[agent.provider] ?? "", refresh.uuidString]) {
            models = nil
            message = nil
            guard let path = providers.paths[agent.provider], let adapter = agent.registry.find(agent.provider) else {
                message = "Choose the installed CLI in Settings."
                return
            }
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
                let result = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                try Task.checkCancellation()
                models = result
                message = nil
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }
}
