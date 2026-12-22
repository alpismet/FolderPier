import Foundation

private struct FinderRecord: Codable {
    let path: String
    let original: String
    let state: String
}

extension LinkLibrary {
    public var finderDirectory: URL { folder.appendingPathComponent("Finder", isDirectory: true) }

    /// The extension receives a separate read-only projection. It never needs
    /// access to the transfer journal, indexes or library lock.
    @discardableResult
    public func publishFinderStatus(create: Bool = false) throws -> URL {
        let directory = finderDirectory
        guard create || FileManager.default.fileExists(atPath: directory.path) else { return directory }
        return try locked {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let snapshot = try snapshot()
            var records = snapshot.entries.map { entry in
                FinderRecord(path: entry.link.url.path, original: entry.link.source.path,
                             state: entry.problem?.rawValue ?? (entry.link.isFolder && !entry.mounted ? "disconnected" : "available"))
            }
            for pair in snapshot.collections {
                let state = pair.problem
                for name in pair.owned.keys where !pair.conflicts.contains(name) {
                    try FolderLink.validate(name)
                    let path = pair.parent.url.appendingPathComponent(name, isDirectory: false)
                    let target = pair.source.url.appendingPathComponent(name, isDirectory: false)
                    let reason = state == .conflict ? nil : state
                    records.append(FinderRecord(path: path.path, original: target.path,
                                                state: reason?.rawValue ?? "available"))
                }
            }
            let file = directory.appendingPathComponent("folderpier-status.json")
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(records.sorted { $0.path < $1.path })
            if (try? Data(contentsOf: file)) != data {
                try data.write(to: file, options: .atomic)
                DistributedNotificationCenter.default().postNotificationName(
                    Notification.Name("com.ismetalp.FolderPier.badges"), object: nil, userInfo: nil,
                    deliverImmediately: true
                )
            }
            return directory
        }
    }
}
