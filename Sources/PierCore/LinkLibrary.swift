import Darwin
import Foundation

struct LibraryState: Codable {
    var version = 2
    var links: [FolderLink] = []
    var transfer: Transfer?
    var collections: [CollectionPair]?

    func link(_ id: UUID) throws -> FolderLink {
        guard let link = links.first(where: { $0.id == id }) else { throw LinkProblem.notFound }
        return link
    }

    func requireIdle() throws {
        if transfer != nil { throw LinkProblem.recovery }
    }
}

public struct LibrarySnapshot: Encodable, Sendable {
    public let entries: [Entry]
    public let transfer: Transfer?
    public let collections: [CollectionPair]
    public let collectionProblems: [String: LinkProblem]

    init(entries: [Entry], transfer: Transfer?, collections: [CollectionPair]) {
        self.entries = entries
        self.transfer = transfer
        self.collections = collections
        var problems = [String: LinkProblem]()
        for pair in collections { problems[pair.id.uuidString] = pair.problem }
        collectionProblems = problems
    }
}

public actor LinkLibrary {
    public static let defaultFolder = URL.applicationSupportDirectory
        .appending(path: "FolderPier", directoryHint: .isDirectory)
    let folder: URL
    private var file: URL { folder.appendingPathComponent("links.json") }

    public init(folder: URL = LinkLibrary.defaultFolder) {
        self.folder = folder
    }

    public func snapshot() throws -> LibrarySnapshot {
        let state = try read()
        return LibrarySnapshot(entries: state.links.map(Entry.init),
                               transfer: state.transfer, collections: state.collections ?? [])
    }

    public func entries() throws -> [Entry] { try snapshot().entries }

    public func add(_ link: FolderLink, preview: Bool = false) throws {
        try locked(preview: preview) {
            var state = try read()
            try state.requireIdle()
            guard !state.links.contains(where: { $0.url.path == link.url.path || $0.id == link.id })
            else { throw LinkProblem.alreadyListed }
            guard !(state.collections ?? []).contains(where: { $0.parent == link.parent })
            else { throw LinkProblem.conflict }
            try link.checkCycle(among: state.links)
            let issue = Entry(link).problem
            if let issue, issue != .missingLink { throw issue }
            if preview { return }
            state.links.append(link)
            try save(state)
            if issue == nil { return }
            do { try link.create() }
            catch {
                state.links.removeLast()
                try save(state)
                throw error
            }
        }
    }

    public func repair(_ id: UUID, preview: Bool = false) throws {
        try locked(preview: preview) {
            let state = try read()
            try state.requireIdle()
            let link = try state.link(id)
            try link.checkCycle(among: state.links)
            let issue = Entry(link).problem
            guard issue == .missingLink else { throw issue ?? LinkProblem.conflict }
            if !preview { try link.create() }
        }
    }

    public func forget(_ id: UUID, preview: Bool = false) throws {
        try locked(preview: preview) {
            var state = try read()
            try state.requireIdle()
            _ = try state.link(id)
            if preview { return }
            try discardIndex(id)
            state.links.removeAll { $0.id == id }
            try save(state)
        }
    }

    func read() throws -> LibraryState {
        do {
            var state = try JSONDecoder().decode(LibraryState.self, from: Data(contentsOf: file))
            guard (1...2).contains(state.version),
                  Set(state.links.map(\.id)).count == state.links.count else { throw LinkProblem.storage }
            for link in state.links {
                try FolderLink.validate(link.name)
                guard link.source.path.hasPrefix("/"), link.parent.path.hasPrefix("/") else {
                    throw LinkProblem.storage
                }
            }
            state.version = 2
            return state
        } catch CocoaError.fileReadNoSuchFile {
            return LibraryState()
        } catch {
            throw LinkProblem.storage
        }
    }

    func save(_ state: LibraryState) throws {
        do {
            let data = try JSONEncoder().encode(state)
            try data.write(to: file, options: .atomic)
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.synchronize()
        } catch { throw LinkProblem.storage }
    }

    func locked<T>(preview: Bool = false, _ body: () throws -> T) throws -> T {
        if preview { return try body() }
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        } catch { throw LinkProblem.storage }
        let lock = Darwin.open(folder.appendingPathComponent("library.lock").path,
                               O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw LinkProblem.storage }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw LinkProblem.busy }
        return try body()
    }
}
