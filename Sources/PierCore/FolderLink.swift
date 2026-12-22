import Foundation

public enum LinkProblem: String, Error, Sendable, CaseIterable, Codable {
    case offline, differentVolume, moved, inaccessible, missingLink, conflict
    case invalidName, recursiveLink, unsupportedVolume, alreadyListed, storage, busy
    case unsafeTree, noSpace, changed, recovery, cancelled, budget, notFound, invalidRequest
    case extensionRequired, profileRequired, mountFailed, disconnectFirst, copyChanged, sourceChanged
}

public struct FolderAnchor: Codable, Hashable, Sendable {
    public let path: String
    public let volumeID: String
    public let volumeName: String
    let mountPath: String
    let inode: UInt64

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    public init(folder: URL) throws {
        guard folder.isFileURL else { throw LinkProblem.inaccessible }
        let resolved = folder.standardizedFileURL.resolvingSymlinksInPath()
        let info: URLResourceValues
        do {
            info = try resolved.resourceValues(forKeys: [
                .volumeURLKey, .volumeNameKey, .volumeUUIDStringKey, .volumeIsLocalKey
            ])
        } catch {
            throw LinkProblem.inaccessible
        }
        guard info.volumeIsLocal == true, let uuid = info.volumeUUIDString,
              let root = info.volume else { throw LinkProblem.unsupportedVolume }
        path = resolved.path
        volumeID = uuid
        volumeName = info.volumeName ?? root.lastPathComponent
        mountPath = root.path
        inode = try DirectoryHandle(path: path).inode
    }

    func open() throws -> DirectoryHandle {
        let root = URL(fileURLWithPath: mountPath, isDirectory: true)
        guard (try? root.checkResourceIsReachable()) == true else { throw LinkProblem.offline }
        // The writable data volume can share the startup disk's visible root.
        // Check the actual directory before assuming the root identifies it.
        if mountPath != "/" {
            guard try root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString == volumeID
            else { throw LinkProblem.differentVolume }
        }
        let directory = try DirectoryHandle(path: path)
        guard directory.inode == inode, url.resolvingSymlinksInPath().path == path else {
            throw LinkProblem.moved
        }
        guard try url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString == volumeID
        else { throw LinkProblem.differentVolume }
        return directory
    }
}

public struct FolderLink: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let source: FolderAnchor
    public let parent: FolderAnchor
    public let name: String

    public internal(set) var directoryID: UInt64?
    public var isFolder: Bool { directoryID != nil }
    public var url: URL { parent.url.appendingPathComponent(name, isDirectory: isFolder) }

    public init(source: FolderAnchor, parent: FolderAnchor, name: String, id: UUID = UUID()) throws {
        try Self.validate(name)
        guard !source.contains(parent) else { throw LinkProblem.recursiveLink }
        self.id = id
        self.source = source
        self.parent = parent
        self.name = name
    }

    static func validate(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.contains(":"), name.utf8.count <= 255,
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              name == name.trimmingCharacters(in: .whitespacesAndNewlines)
        else { throw LinkProblem.invalidName }
    }

    // A chain of otherwise valid directory links can point back into itself.
    // Traverse the catalog, never the contents of the user's folders.
    func checkCycle(among links: [FolderLink]) throws {
        var pending = [source]
        var visited = Set<FolderAnchor>()
        while let current = pending.popLast() {
            guard visited.insert(current).inserted else { continue }
            if current.contains(parent) { throw LinkProblem.recursiveLink }
            for other in links where current.contains(other.parent) {
                pending.append(other.source)
            }
        }
    }

    func inspect() throws {
        try Self.validate(name)
        _ = try source.open()
        if isFolder {
            _ = try mounted()
            return
        }
        let directory = try parent.open()
        guard try directory.destination(of: name) == source.path else {
            throw LinkProblem.conflict
        }
    }
}

extension FolderAnchor {
    func contains(_ other: FolderAnchor) -> Bool {
        if volumeID == other.volumeID && inode == other.inode { return true }
        let parts = url.pathComponents
        let candidate = other.url.pathComponents
        if candidate.starts(with: parts) { return true }
        // A case-insensitive volume may have been reached through a different spelling.
        guard volumeID == other.volumeID, candidate.count > parts.count else { return false }
        let prefix = NSString.path(withComponents: Array(candidate.prefix(parts.count)))
        return (try? DirectoryHandle(path: prefix).inode) == inode
    }
}

public struct Entry: Identifiable, Hashable, Sendable, Encodable {
    public var id: UUID { link.id }
    public let link: FolderLink
    public let problem: LinkProblem?
    public let mounted: Bool

    public init(_ link: FolderLink) {
        self.link = link
        mounted = link.isFolder && (try? link.mounted()) == true
        do {
            try link.inspect()
            problem = nil
        } catch {
            problem = error as? LinkProblem ?? .inaccessible
        }
    }
}
