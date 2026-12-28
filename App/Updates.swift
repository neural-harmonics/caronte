import Combine
import Sparkle
import SwiftUI

@MainActor final class SoftwareUpdates: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = SoftwareUpdates()
    private var controller: SPUStandardUpdaterController?
    private weak var workspace: Workspace?
    @Published private(set) var canCheck = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var automatic = false
    @Published private(set) var downloads = false
    @Published private(set) var beta = UserDefaults.standard.bool(forKey: "updates.beta")

    var enabled: Bool { controller != nil }

    func start(in workspace: Workspace) {
        #if !DEBUG && arch(arm64)
        guard controller == nil,
            let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
            Data(base64Encoded: key)?.count == 32 else { return }
        self.workspace = workspace
        let control = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        controller = control
        let updater = control.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$downloads)
        control.startUpdater()
        #endif
    }

    var channels: Set<String> { beta ? ["beta"] : [] }
    var feedOverride: String? {
        beta ? "https://neural-harmonics.github.io/caronte/beta/appcast.xml" : nil
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> { channels }
    func feedURLString(for updater: SPUUpdater) -> String? { feedOverride }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        guard let workspace else { return false }
        return workspace.endingTerminals.isEmpty && workspace.editorWindow == nil
    }

    func setBeta(_ enabled: Bool) {
        beta = enabled
        UserDefaults.standard.set(enabled, forKey: "updates.beta")
        controller?.updater.resetUpdateCycle()
    }

    func setAutomatic(_ value: Bool) { controller?.updater.automaticallyChecksForUpdates = value }
    func setDownloads(_ value: Bool) { controller?.updater.automaticallyDownloadsUpdates = value }
    func check() { controller?.checkForUpdates(nil) }
}

struct UpdateButton: View {
    @ObservedObject private var updates = SoftwareUpdates.shared

    var body: some View {
        Button("Check for Updates…", action: updates.check).disabled(!updates.canCheck)
    }
}

struct UpdateSettings: View {
    @ObservedObject private var updates = SoftwareUpdates.shared
    private let info = Bundle.main.infoDictionary ?? [:]

    var body: some View {
        let version = info["CFBundleShortVersionString"] as? String ?? "—"
        let build = info["CFBundleVersion"] as? String ?? "—"
        Label("Caronte \(version) (\(build))", systemImage: "arrow.triangle.2.circlepath")
            .font(.headline)
        if updates.enabled {
            Text("Apple silicon · macOS 14 or later").foregroundStyle(.secondary)
            Divider()
            Toggle("Automatically check for updates",
                isOn: Binding(get: { updates.automatic }, set: updates.setAutomatic))
            Toggle("Automatically download updates",
                isOn: Binding(get: { updates.downloads }, set: updates.setDownloads))
                .disabled(!updates.automatic)
            Picker("Channel", selection: Binding(get: { updates.beta }, set: updates.setBeta)) {
                Text("Stable").tag(false)
                Text("Beta").tag(true)
            }.pickerStyle(.segmented)
            if updates.beta {
                Text("Beta includes early releases. Returning to Stable waits for a newer stable build.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                if let date = updates.lastCheck {
                    Text("Last checked \(date.formatted())").foregroundStyle(.secondary)
                }
                Spacer()
                UpdateButton()
            }
        } else {
            Text("Updates are available in signed Apple silicon releases.")
                .foregroundStyle(.secondary)
        }
    }
}
