import Darwin
import Foundation

struct LibraryState: Codable {
    var version = 2
    var links: [FolderLink] = []
    var transfer: Transfer?
    var collections: [CollectionPair]?
    var images: [ImageFolder]?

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
    public let images: [ImageEntry]

    init(entries: [Entry], transfer: Transfer?, collections: [CollectionPair], images: [ImageFolder]) {
        self.entries = entries
        self.transfer = transfer
        self.collections = collections
        self.images = images.map(ImageEntry.init)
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
                               transfer: state.transfer, collections: state.collections ?? [], images: state.images ?? [])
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
            guard !(state.images ?? []).contains(where: {
                $0.encloses(link.source) || $0.encloses(link.parent) || $0.url.path == link.url.path
            }) else { throw LinkProblem.conflict }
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
            guard (1...3).contains(state.version),
                  Set(state.links.map(\.id)).count == state.links.count else { throw LinkProblem.storage }
            for link in state.links {
                try FolderLink.validate(link.name)
                guard link.source.path.hasPrefix("/"), link.parent.path.hasPrefix("/") else {
                    throw LinkProblem.storage
                }
            }
            for i in (state.images ?? []).indices {
                guard var image = state.images?[i] else { throw LinkProblem.storage }
                try FolderLink.validate(image.name)
                try FolderLink.validate(image.file)
                guard image.parent.path.hasPrefix("/"), image.imageDirectory.path.hasPrefix("/"),
                      image.file.lowercased().hasSuffix(".sparseimage"), image.volumeID != nil,
                      image.folderID != nil, !image.name.hasPrefix(".")
                else { throw LinkProblem.storage }
                if image.replacement != nil {
                    image.reconcileCatalog()
                    state.images?[i] = image
                }
            }
            state.version = (state.images ?? []).isEmpty ? 2 : 3
            return state
        } catch CocoaError.fileReadNoSuchFile {
            return LibraryState()
        } catch {
            throw LinkProblem.storage
        }
    }

    func save(_ state: LibraryState) throws {
        do {
            var stored = state
            stored.version = (state.images ?? []).isEmpty ? 2 : 3
            let data = try JSONEncoder().encode(stored)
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
