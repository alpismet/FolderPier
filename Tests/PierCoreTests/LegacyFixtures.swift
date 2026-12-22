import Darwin
import Foundation
@testable import PierCore

// Rebuild old on-disk layouts for compatibility tests only.
extension LinkLibrary {
    func add(_ link: FolderLink, preview: Bool = false) throws {
        try locked(preview: preview) {
            var state = try read()
            try state.validateNew(link)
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

    func repair(_ id: UUID, preview: Bool = false) throws {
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
}

extension FolderLink {
    func create() throws {
        guard !isFolder else { throw LinkProblem.invalidRequest }
        try Self.validate(name)
        _ = try source.open()
        let directory = try parent.open()
        try directory.link(name: name, target: source.path)
    }
}

extension DirectoryHandle {
    func link(name: String, target: String) throws {
        // symlinkat fails atomically on any existing entry, including a dangling symlink.
        guard symlinkat(target, descriptor, name) == 0 else {
            throw errno == EEXIST ? LinkProblem.conflict : LinkProblem.inaccessible
        }
    }
}

extension LinkLibrary {
    func collect(_ pair: CollectionPair) throws -> CollectionPair {
        var state = try read()
        var saved = pair
        let parent = try pair.parent.open()
        for file in try FileManager.default.contentsOfDirectory(at: pair.source.url,
                                                                includingPropertiesForKeys: nil) {
            let name = file.lastPathComponent
            try parent.link(name: name, target: file.path)
            saved.owned[name] = try parent.childID(name)
        }
        state.collections = (state.collections ?? []) + [saved]
        try save(state)
        return saved
    }
}
