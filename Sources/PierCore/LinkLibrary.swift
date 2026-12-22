import Darwin
import Foundation

public actor LinkLibrary {
    private let folder: URL
    private var file: URL { folder.appendingPathComponent("links.json") }

    public init(folder: URL) {
        self.folder = folder
    }

    public func entries() throws -> [Entry] {
        try read().map(Entry.init)
    }

    public func add(_ link: FolderLink) throws {
        try locked {
            let links = try read()
            guard !links.contains(where: { $0.url.path == link.url.path }) else {
                throw LinkProblem.alreadyListed
            }
            try link.checkCycle(among: links)
            let state = Entry(link).problem
            if let state, state != .missingLink { throw state }

            // Write intent first. After interruption the user can repair a missing
            // link. A failed operation never requires removing a filesystem item.
            try save(links + [link])
            // A previously forgotten link with this exact target can be tracked again.
            if state == nil { return }
            do {
                try link.create()
            } catch {
                try save(links)
                throw error
            }
        }
    }

    public func repair(_ id: UUID) throws {
        try locked {
            let links = try read()
            guard let link = links.first(where: { $0.id == id }) else {
                throw LinkProblem.storage
            }
            try link.checkCycle(among: links)
            try link.create()
        }
    }

    /// Forgetting is intentionally independent of the disk's availability.
    public func forget(_ id: UUID) throws {
        try locked {
            try save(try read().filter { $0.id != id })
        }
    }

    private struct Document: Codable {
        let version: Int
        let links: [FolderLink]
    }

    private func read() throws -> [FolderLink] {
        do {
            let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: file))
            guard document.version == 1, Set(document.links.map(\.id)).count == document.links.count
            else { throw LinkProblem.storage }
            for link in document.links {
                try FolderLink.validate(link.name)
                guard link.source.path.hasPrefix("/"), link.parent.path.hasPrefix("/") else {
                    throw LinkProblem.storage
                }
            }
            return document.links
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            throw LinkProblem.storage
        }
    }

    private func save(_ links: [FolderLink]) throws {
        do {
            let data = try JSONEncoder().encode(Document(version: 1, links: links))
            try data.write(to: file, options: .atomic)
        } catch {
            throw LinkProblem.storage
        }
    }

    private func locked(_ body: () throws -> Void) throws {
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw LinkProblem.storage
        }
        let lock = Darwin.open(folder.appendingPathComponent("library.lock").path,
                               O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw LinkProblem.storage }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw LinkProblem.busy }
        try body()
    }
}
