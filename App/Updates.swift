import Combine
import Sparkle
import SwiftUI

@MainActor final class SoftwareUpdates: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = SoftwareUpdates()
    private var controller: SPUStandardUpdaterController?
    private weak var workspace: Workspace?
    @Published private(set) var updaterReady = false
    #if DEBUG
    @Published var localFeed = SoftwareUpdates.localFeedURL(
        Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
    )?.absoluteString ?? "http://127.0.0.1:8000/appcast.xml"
    private var selectedFeed: String?

    static func localFeedURL(_ address: String) -> URL? {
        guard let parts = URLComponents(string: address),
            parts.scheme == "http", ["127.0.0.1", "localhost"].contains(parts.host),
            parts.user == nil, parts.password == nil, parts.fragment == nil,
            parts.path.hasSuffix("/appcast.xml"),
            parts.port.map({ (1...65535).contains($0) }) ?? true,
            let url = parts.url, url.absoluteString == address else { return nil }
        return url
    }
    #else
    @Published private(set) var lastCheck: Date?
    @Published private(set) var automatic = false
    @Published private(set) var downloads = false
    @Published private(set) var beta = UserDefaults.standard.bool(forKey: "updates.beta")
    #endif

    var enabled: Bool { controller != nil }
    var canCheck: Bool {
        #if DEBUG
        hasSigningKey && feedOverride != nil && (!enabled || updaterReady)
        #else
        updaterReady
        #endif
    }

    var hasSigningKey: Bool {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String else {
            return false
        }
        return Data(base64Encoded: key)?.count == 32
    }

    func start(in workspace: Workspace) {
        self.workspace = workspace
        #if !DEBUG && arch(arm64)
        startUpdater()
        #endif
    }

    private func startUpdater() {
        guard controller == nil, hasSigningKey else { return }
        let control = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        controller = control
        let updater = control.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$updaterReady)
        #if DEBUG
        updater.automaticallyChecksForUpdates = false
        updater.automaticallyDownloadsUpdates = false
        #else
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$downloads)
        #endif
        control.startUpdater()
    }

    #if DEBUG
    var channels: Set<String> { [] }
    var feedOverride: String? { Self.localFeedURL(localFeed)?.absoluteString }
    #else
    var channels: Set<String> { beta ? ["beta"] : [] }
    var feedOverride: String? {
        beta ? "https://neural-harmonics.github.io/caronte/beta/appcast.xml" : nil
    }
    #endif

    func allowedChannels(for updater: SPUUpdater) -> Set<String> { channels }
    func feedURLString(for updater: SPUUpdater) -> String? {
        #if DEBUG
        selectedFeed
        #else
        feedOverride
        #endif
    }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        guard let workspace else { return false }
        return workspace.endingTerminals.isEmpty && workspace.editorWindow == nil
    }

    #if !DEBUG
    func setBeta(_ enabled: Bool) {
        beta = enabled
        UserDefaults.standard.set(enabled, forKey: "updates.beta")
        controller?.updater.resetUpdateCycle()
    }

    func setAutomatic(_ value: Bool) { controller?.updater.automaticallyChecksForUpdates = value }
    func setDownloads(_ value: Bool) { controller?.updater.automaticallyDownloadsUpdates = value }
    #endif

    func check() {
        #if DEBUG
        guard canCheck else { return }
        selectedFeed = feedOverride
        startUpdater()
        #endif
        controller?.checkForUpdates(nil)
    }
}

struct UpdateButton: View {
    @ObservedObject private var updates = SoftwareUpdates.shared

    var body: some View {
        Button("Check for Updates…", action: updates.check).disabled(!updates.canCheck)
    }
}

struct InstalledVersion {
    let version: String
    let build: String

    init(info: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        let marketing = info["CFBundleShortVersionString"] as? String ?? "—"
        build = info["CFBundleVersion"] as? String ?? "—"
        let tag = (info["NHReleaseTag"] ?? info["CaronteReleaseTag"]) as? String
        let betaPrefix = "v\(marketing)-beta."
        if let tag, tag == "v\(marketing)" {
            version = tag
        } else if let tag, tag.hasPrefix(betaPrefix),
                  tag.dropFirst(betaPrefix.count).wholeMatch(of: #/[1-9][0-9]*/#) != nil {
            // A promoted DMG retains the original beta's bundle metadata.
            version = "\(tag) · build origin"
        } else {
            version = marketing
        }
    }

    var label: String { "Caronte \(version) (build \(build))" }
}

struct UpdateSettings: View {
    @ObservedObject private var updates = SoftwareUpdates.shared
    private let installed = InstalledVersion()

    var body: some View {
        Label(installed.label, systemImage: "arrow.triangle.2.circlepath")
            .font(.headline)
        #if DEBUG
        Divider()
        Text("Local appcast URL").font(.headline)
        TextField("Local appcast URL", text: $updates.localFeed)
            .textFieldStyle(.roundedBorder)
            .disabled(updates.enabled && !updates.updaterReady)
        if updates.feedOverride == nil {
            Text("Enter an HTTP URL on 127.0.0.1 or localhost ending in /appcast.xml.")
                .foregroundStyle(.secondary)
        } else if !updates.hasSigningKey {
            Text("Run Tests/local_update.py to prepare a signed Debug build and local feed.")
                .foregroundStyle(.secondary)
        }
        UpdateButton()
        #else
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
        #endif
    }
}
