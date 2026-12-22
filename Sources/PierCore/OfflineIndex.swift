import Foundation

public struct OfflineIndex: Codable, Sendable {
    public struct Item: Identifiable, Codable, Hashable, Sendable {
        public var id: String { path }
        public let path: String
        public let directory: Bool
        public let bytes: Int
        public let modified: Date?
    }

    public static let maxBytes = 8 * 1024 * 1024
    public let linkID: UUID
    public let captured: Date
    public let items: [Item]

    public func search(_ query: String) -> [Item] {
        query.isEmpty ? items : items.filter { $0.path.localizedStandardContains(query) }
    }

    static func scan(_ link: FolderLink, limit: Int) throws -> OfflineIndex {
        try link.inspect()
        let result = try scan(link.source, id: link.id, limit: limit)
        try link.inspect()
        return result
    }

    static func scan(_ root: FolderAnchor, id: UUID, limit: Int = maxBytes) throws -> OfflineIndex {
        _ = try root.open()
        var pending = [(root.url, "")]
        var items: [Item] = []
        var used = 0
        while let (parent, prefix) = pending.popLast() {
            try Task.checkCancellation()
            guard parent.resolvingSymlinksInPath().path == parent.standardizedFileURL.path,
                  try parent.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString == root.volumeID
            else { throw LinkProblem.changed }
            let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey,
                                            .contentModificationDateKey, .volumeUUIDStringKey, .isPackageKey]
            for child in try FileManager.default.contentsOfDirectory(
                at: parent, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
            ) {
                try Task.checkCancellation()
                let info = try child.resourceValues(forKeys: keys)
                guard info.isSymbolicLink == false, info.volumeUUIDString == root.volumeID else { continue }
                // Directory enumeration may use /private/var for a root anchored at /var.
                // Track the relative path by child name, independent of the mount prefix.
                let path = prefix + child.lastPathComponent
                used += path.utf8.count + 96
                guard used <= limit else { throw LinkProblem.budget }
                let directory = info.isDirectory == true
                items.append(Item(path: path, directory: directory, bytes: info.fileSize ?? 0,
                                  modified: info.contentModificationDate))
                if directory && info.isPackage != true {
                    pending.append((parent.appendingPathComponent(child.lastPathComponent, isDirectory: true),
                                    path + "/"))
                }
            }
        }
        _ = try root.open()
        items.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return OfflineIndex(linkID: id, captured: Date(), items: items)
    }
}

extension LinkLibrary {
    /// An offline catalog is for display only. Recheck each path component
    /// on the live source before asking Finder to reveal a selected item.
    public func revealURL(_ id: UUID, item: OfflineIndex.Item) throws -> URL {
        let link = try read().link(id)
        try link.inspect()
        var location = link.source.url
        let components = item.path.components(separatedBy: "/")
        for (i, name) in components.enumerated() {
            guard !name.isEmpty, !name.hasPrefix(".") else { throw LinkProblem.invalidName }
            location = location.appendingPathComponent(name, isDirectory: false)
            let data = try location.resourceValues(forKeys: [.isSymbolicLinkKey, .volumeUUIDStringKey,
                                                             .isDirectoryKey, .isRegularFileKey])
            let folder = i + 1 < components.count || item.directory
            guard data.isSymbolicLink == false, data.volumeUUIDString == link.source.volumeID,
                  folder ? data.isDirectory == true : data.isRegularFile == true
            else { throw LinkProblem.changed }
        }
        try link.inspect()
        return location
    }

    private func indexFile(_ id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString + ".index")
    }

    public func index(_ id: UUID) throws -> OfflineIndex? {
        _ = try read().link(id)
        do {
            let data = try Data(contentsOf: indexFile(id))
            guard data.count <= OfflineIndex.maxBytes else { throw LinkProblem.budget }
            let result = try JSONDecoder().decode(OfflineIndex.self, from: data)
            guard result.linkID == id else { throw LinkProblem.storage }
            return result
        } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    public func capture(_ id: UUID, preview: Bool = false,
                        limit: Int = OfflineIndex.maxBytes) throws -> OfflineIndex {
        try locked(preview: preview) {
            let state = try read()
            try state.requireIdle()
            guard limit > 0, limit <= OfflineIndex.maxBytes else { throw LinkProblem.budget }
            let result = try OfflineIndex.scan(state.link(id), limit: limit)
            let data = try JSONEncoder().encode(result)
            guard data.count <= limit else { throw LinkProblem.budget }
            try Task.checkCancellation()
            if !preview { try data.write(to: indexFile(id), options: .atomic) }
            return result
        }
    }

    func discardIndex(_ id: UUID) throws {
        if unlink(indexFile(id).path) != 0 && errno != ENOENT { throw LinkProblem.storage }
    }

    public func clearIndex(_ id: UUID, preview: Bool = false) throws {
        try locked(preview: preview) {
            let state = try read()
            try state.requireIdle()
            _ = try state.link(id)
            if !preview { try discardIndex(id) }
        }
    }
}
