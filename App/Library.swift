import NHDrawer
import NHTerminalUI
import Foundation
import TerminalKit

/// An empty library has no layouts. The active layout is first in storage.
struct TerminalLibrary: Codable {
    let version: Int
    let revision: UUID
    let layouts: [TerminalLayout]
    let shells: [UUID: Shell]
    let legacyPanes: [UUID: Shell]?
    let profiles: [TerminalProfile]
    let catalog: ThemeCatalog?
    let imported: [ShellPalette]
    let themeFavorites: Set<String>?
    let themeOrigins: [String: ThemeOrigin]?
    let shelf: Bool
    let hosts: [SSHHost]?

    init(_ workspace: SavedWorkspace) {
        version = 2
        revision = UUID()
        layouts = workspace.layouts
        shells = workspace.shells
        legacyPanes = workspace.legacyPanes
        profiles = workspace.profiles
        catalog = workspace.catalog
        imported = workspace.imported
        themeFavorites = workspace.themeFavorites
        themeOrigins = workspace.themeOrigins
        hosts = workspace.availableHosts
        shelf = workspace.shelf ?? false
    }

    func validated() throws -> SavedWorkspace {
        guard (1...2).contains(version), layouts.isEmpty == shells.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        var result = SavedWorkspace()
        if let first = layouts.first { result.layout = first }
        result.others = Array(layouts.dropFirst())
        result.hosts = hosts
        result.shells = shells
        result.legacyPanes = legacyPanes
        result.profiles = profiles
        result.catalog = catalog
        result.imported = imported
        result.themeFavorites = themeFavorites
        result.themeOrigins = themeOrigins
        result.shelf = shelf || shells.isEmpty
        guard result.validate(legacy: version == 1) else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }
}

struct LibraryStore {
    let legacy: URL
    var file: URL { legacy.deletingLastPathComponent().appendingPathComponent("library.json") }
    private(set) var revision: UUID?

    @MainActor mutating func load(createInitialShell: Bool) throws -> SavedWorkspace {
        func read(_ url: URL) throws -> Data? {
            do { return try Data(contentsOf: url) }
            catch CocoaError.fileReadNoSuchFile { return nil }
        }
        let source: URL
        let data: Data
        if let contents = try read(file) {
            source = file
            data = contents
        } else if let contents = try read(legacy) {
            source = legacy
            data = contents
        } else {
            var value = SavedWorkspace()
            if !createInitialShell {
                value.shells = [:]
                value.shelf = true
            }
            try save(value)
            return value
        }
        let original: SavedWorkspace
        if source == file {
            let library = try JSONDecoder().decode(TerminalLibrary.self, from: data)
            original = try library.validated()
            revision = library.revision
            if library.version == 2 { return original }
        } else {
            original = try JSONDecoder().decode(SavedWorkspace.self, from: data)
            guard !original.shells.isEmpty, original.validate(legacy: true) else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        var value = original
        value.hosts = original.availableHosts
        var aliases = [NHDrawerResourceID: NHDrawerResourceID]()
        for var layout in original.layouts {
            // Splits were inserted after the source, so the leftmost leaf
            // owns the window's launch configuration and stable drawer ID.
            let root = layout.tree.terminals[0]
            let resource = NHDrawerResourceID("terminal", root)
            aliases[.init("layout", layout.id)] = resource
            for id in layout.tree.terminals where id != root {
                aliases[.init("terminal", id)] = resource
                let state = layout.state(id)
                let shell = value.shells.removeValue(forKey: id)!
                if value.legacyPanes == nil { value.legacyPanes = [:] }
                value.legacyPanes?[id] = shell
                layout.set(TerminalPaneState(terminal: root, directory: state.directory ?? shell.folder,
                    profile: state.profile, zoom: state.zoom), for: id)
            }
            value[layout: layout.id] = layout
        }
        guard value.valid else { throw CocoaError(.fileReadCorruptFile) }
        // Rewrite aliases before publishing v2. All destinations also exist in
        // v1, so interruption here is safe and repeating the rewrite is a no-op.
        let groups = file.deletingLastPathComponent().appendingPathComponent("groups.json")
        let drawer = NHDrawerFileStore(url: groups)
        _ = try NHDrawerService(fixed: [NHDrawerTab(.fixed("terminals"), title: "Terminals", placement: .fixed)],
            store: drawer)
        let saved = try drawer.load()
        var tabs = [NHDrawerTab]()
        for tab in saved.tabs {
            var id = tab.id
            if case .resource(let old) = id { id = .resource(aliases[old] ?? old) }
            if let index = tabs.firstIndex(where: { $0.id == id }) {
                if tab.placement == .pinned && tabs[index].placement != .pinned {
                    tabs[index] = NHDrawerTab(id, title: tab.title, placement: .pinned, color: tab.color,
                        customColor: tab.customColor)
                }
                continue
            }
            var seen = Set<NHDrawerResourceID>()
            let members = tab.members.map { aliases[$0] ?? $0 }.filter { seen.insert($0).inserted }
            tabs.append(NHDrawerTab(id, title: tab.title, placement: tab.placement, color: tab.color,
                customColor: tab.customColor, members: members))
        }
        func backup(_ url: URL, bytes: Data) throws {
            let copy = url.appendingPathExtension("pre-v2")
            if !FileManager.default.fileExists(atPath: copy.path) {
                try bytes.write(to: copy, options: .atomic)
            }
        }
        try save(value) {
            try backup(source, bytes: data)
            if saved.revision != nil { try backup(groups, bytes: Data(contentsOf: groups)) }
            if tabs != saved.tabs { _ = try drawer.save(tabs, expecting: saved.revision) }
        }
        return value
    }

    mutating func save(_ value: SavedWorkspace, beforeWrite: () throws -> Void = {}) throws {
        guard value.valid else { throw CocoaError(.fileWriteUnknown) }
        let next = TerminalLibrary(value)
        let bytes = try JSONEncoder().encode(next)
        _ = try JSONDecoder().decode(TerminalLibrary.self, from: bytes).validated()
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(file.path + ".lock", O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw RemoteFailure("The library is busy. Retry the save.") }
        let disk: UUID?
        do {
            disk = try JSONDecoder().decode(TerminalLibrary.self, from: Data(contentsOf: file)).revision
        } catch CocoaError.fileReadNoSuchFile { disk = nil }
        guard revision == disk else { throw RemoteFailure("The library changed. Reopen Caronte to review it.") }
        try beforeWrite()
        try bytes.write(to: file, options: .atomic)
        revision = next.revision
    }
}

extension TerminalTree {
    func validate(ids: inout Set<UUID>) -> Bool {
        switch self {
        case .pane(let id): return ids.insert(id).inserted
        case .split(let id, _, let ratio, let left, let right):
            return ids.insert(id).inserted && ratio > 0 && ratio < 1
                && left.validate(ids: &ids) && right.validate(ids: &ids)
        }
    }
}
