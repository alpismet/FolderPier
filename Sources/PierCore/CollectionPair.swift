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

    // Older versions generated one symlink per child. A rescan only checks
    // ownership and reports drift. Never create or remove filesystem entries.
    mutating func inspectOwnedItems() throws {
        let origin = try source.open()
        let directory = try parent.open()
        conflicts = []
        for name in owned.keys.sorted() {
            try Task.checkCancellation()
            try FolderLink.validate(name)
            let target = source.url.appendingPathComponent(name, isDirectory: false).path
            guard try origin.childID(name) != nil, try directory.childID(name) == owned[name],
                  (try? directory.destination(of: name)) == target else {
                conflicts.append(name)
                continue
            }
        }
        _ = try source.open()
        _ = try parent.open()
    }
}

public enum CollectionAction: String, Sendable { case sync, pause, enable, forget, automatic }

extension LinkLibrary {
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
                do { try pair.inspectOwnedItems() }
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
