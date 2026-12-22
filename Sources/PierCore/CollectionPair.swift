import Darwin
import Foundation

public struct CollectionPair: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let source: FolderAnchor
    public let parent: FolderAnchor
    public var enabled = true
    public internal(set) var owned: [String: UInt64] = [:]
    public internal(set) var conflicts: [String] = []

    public init(source: FolderAnchor, parent: FolderAnchor) throws {
        guard !source.contains(parent), !parent.contains(source) else { throw LinkProblem.recursiveLink }
        self.id = UUID()
        self.source = source
        self.parent = parent
    }

    public var problem: LinkProblem? {
        do {
            _ = try source.open()
            _ = try parent.open()
            return conflicts.isEmpty ? nil : .conflict
        } catch { return error as? LinkProblem ?? .inaccessible }
    }

    private func names() throws -> Set<String> {
        _ = try source.open()
        var result = Set<String>()
        for item in try FileManager.default.contentsOfDirectory(
            at: source.url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) {
            let values = try item.resourceValues(forKeys: [.isSymbolicLinkKey, .volumeUUIDStringKey,
                                                           .isDirectoryKey, .isRegularFileKey])
            guard values.isSymbolicLink == false, values.volumeUUIDString == source.volumeID,
                  values.isDirectory == true || values.isRegularFile == true else { continue }
            try FolderLink.validate(item.lastPathComponent)
            result.insert(item.lastPathComponent)
        }
        _ = try source.open()
        return result
    }

    mutating func reconcile(preview: Bool) throws {
        let desired = try names()
        let directory = try parent.open()
        conflicts = []
        for name in desired.union(owned.keys).sorted() {
            try Task.checkCancellation()
            let target = source.url.appendingPathComponent(name, isDirectory: false).path
            if let current = try directory.childID(name) {
                guard owned[name] == current, (try? directory.destination(of: name)) == target else {
                    conflicts.append(name)
                    continue
                }
                if !desired.contains(name) {
                    let origin = try source.open()
                    guard try origin.childID(name) == nil else { continue }
                    // Quarantine with an exclusive rename before inspecting ownership again.
                    // A concurrently substituted entry must never be unlinked.
                    if !preview {
                        let parked = ".folderpier-" + UUID().uuidString
                        try directory.rename(name, to: parked)
                        guard try directory.childID(parked) == current,
                              (try? directory.destination(of: parked)) == target else {
                            try directory.rename(parked, to: name)
                            throw LinkProblem.changed
                        }
                        guard unlinkat(directory.descriptor, parked, 0) == 0 else {
                            try directory.rename(parked, to: name)
                            throw LinkProblem.inaccessible
                        }
                    }
                    owned.removeValue(forKey: name)
                }
            } else if desired.contains(name) {
                _ = try source.open()
                if !preview {
                    try directory.link(name: name, target: target)
                    guard let inode = try directory.childID(name), try directory.destination(of: name) == target
                    else { throw LinkProblem.changed }
                    owned[name] = inode
                }
            } else {
                owned.removeValue(forKey: name)
            }
        }
    }
}

public enum CollectionAction: String, Sendable { case sync, pause, enable, forget, automatic }

extension LinkLibrary {
    public func collect(_ pair: CollectionPair, preview: Bool = false) throws -> CollectionPair {
        try locked(preview: preview) {
            var state = try read()
            try state.requireIdle()
            let existing = state.collections ?? []
            let endpoints = existing.flatMap { [$0.source, $0.parent] }
                + state.links.flatMap { [$0.source, $0.parent] }
                + (state.images ?? []).flatMap { [$0.parent, $0.imageDirectory] }
            guard !endpoints.contains(where: {
                pair.parent.contains($0) || $0.contains(pair.parent) || $0.contains(pair.source) || pair.source.contains($0)
            }) else { throw LinkProblem.conflict }
            var newPair = pair
            if !preview {
                state.collections = existing + [newPair]
                try save(state)
            }
            do { try newPair.reconcile(preview: preview) }
            catch {
                if !preview {
                    state.collections = existing + [newPair]
                    try save(state)
                }
                throw error
            }
            if !preview {
                state.collections = existing + [newPair]
                try save(state)
            }
            return newPair
        }
    }

    public func collection(_ id: UUID, action: CollectionAction, preview: Bool = false) throws -> CollectionPair {
        try locked(preview: preview) {
            var state = try read()
            try state.requireIdle()
            guard var pairs = state.collections, let position = pairs.firstIndex(where: { $0.id == id })
            else { throw LinkProblem.notFound }
            var pair = pairs[position]
            switch action {
            case .pause: pair.enabled = false
            case .enable: pair.enabled = true
            case .forget: pairs.remove(at: position)
            case .automatic where !pair.enabled: return pair
            case .automatic, .sync: break
            }
            if action == .sync || action == .enable || action == .automatic {
                do { try pair.reconcile(preview: preview) }
                catch {
                    if !preview {
                        pairs[position] = pair
                        state.collections = pairs
                        try save(state)
                    }
                    throw error
                }
            }
            if action != .forget {
                if pairs[position] == pair { return pair }
                pairs[position] = pair
            }
            state.collections = pairs
            if !preview { try save(state) }
            return pair
        }
    }
}
