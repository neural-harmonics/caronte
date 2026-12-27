import NHTerminalUI
import Foundation
import TerminalKit

/// An empty library has no layouts. The active layout is first in storage.
struct TerminalLibrary: Codable {
    let version: Int
    let revision: UUID
    let layouts: [TerminalLayout]
    let shells: [UUID: Shell]
    let profiles: [TerminalProfile]
    let catalog: ThemeCatalog?
    let imported: [ShellPalette]
    let shelf: Bool
    let hosts: [RemoteHost]?

    init(_ workspace: SavedWorkspace) {
        version = 1
        revision = UUID()
        layouts = workspace.layouts
        shells = workspace.shells
        profiles = workspace.profiles
        catalog = workspace.catalog
        imported = workspace.imported
        hosts = workspace.availableHosts
        shelf = workspace.shelf ?? false
    }

    func validated() throws -> SavedWorkspace {
        guard version == 1, layouts.isEmpty == shells.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        var result = SavedWorkspace()
        if let first = layouts.first { result.layout = first }
        result.others = Array(layouts.dropFirst())
        result.hosts = hosts
        result.shells = shells
        result.profiles = profiles
        result.catalog = catalog
        result.imported = imported
        result.shelf = shelf || shells.isEmpty
        guard result.valid else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }
}

struct LibraryStore {
    let legacy: URL
    var file: URL { legacy.deletingLastPathComponent().appendingPathComponent("library.json") }
    private(set) var revision: UUID?

    mutating func load(createInitialShell: Bool) throws -> SavedWorkspace {
        do {
            let library = try JSONDecoder().decode(TerminalLibrary.self, from: Data(contentsOf: file))
            let value = try library.validated()
            revision = library.revision
            return value
        } catch CocoaError.fileReadNoSuchFile {
            // Only a missing library permits migration. Never fall back on a decoding error.
        }
        var value: SavedWorkspace
        do {
            value = try JSONDecoder().decode(SavedWorkspace.self, from: Data(contentsOf: legacy))
            guard !value.shells.isEmpty, value.valid else { throw CocoaError(.fileReadCorruptFile) }
        } catch CocoaError.fileReadNoSuchFile {
            value = SavedWorkspace()
            if !createInitialShell {
                value.shells = [:]
                value.shelf = true
            }
        }
        try save(value)
        return value
    }

    mutating func save(_ value: SavedWorkspace) throws {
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
