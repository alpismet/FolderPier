import CryptoKit
import Darwin
import Foundation

public struct Transfer: Codable, Identifiable, Sendable {
    public enum Phase: String, Codable, Sendable { case copying, prepared, review, undoing, recycling }
    public let id: UUID
    public let returning: Bool
    // Absent in older journals, whose replacement could be a symlink.
    public private(set) var usesFolder: Bool?
    public let source: FolderAnchor
    public let destination: FolderAnchor
    public let parent: FolderAnchor
    public let name: String
    public let bytes: Int64
    public let count: Int
    public private(set) var phase: Phase = .copying
    let originalLink: FolderLink?
    let initialID: UInt64
    let fingerprint: Data
    private var replacementID: UInt64?
    private var copyID: UInt64?
    private var installedLink: FolderLink?

    public var local: URL { parent.url.appendingPathComponent(name, isDirectory: false) }
    public var output: URL { destination.url.appendingPathComponent(name, isDirectory: true) }
    private var temporaryName: String { ".folderpier-" + id.uuidString }
    public var stage: URL { destination.url.appendingPathComponent(temporaryName, isDirectory: true) }
    public var alternate: URL { parent.url.appendingPathComponent(temporaryName, isDirectory: false) }
    public var backup: URL { returning ? source.url : alternate }

    // Exclude the transient job UUID and the stage name. A new scan must agree
    // with the exact folders and file manifest the caller approved.
    public func planID() throws -> String {
        struct Plan: Encodable {
            let source, parent, destination: FolderAnchor
            let name: String
            let link: UUID?
            let initialID: UInt64
            let fingerprint: Data
        }
        let plan = Plan(source: source, parent: parent, destination: destination, name: name,
                        link: originalLink?.id, initialID: initialID, fingerprint: fingerprint)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return SHA256.hash(data: try encoder.encode(plan)).map { String(format: "%02x", $0) }.joined()
    }

    public var actions: [TransferAction] {
        switch phase {
        case .copying: copyID == nil ? [.abandon] : [.discard, .abandon]
        case .prepared: [.resume, .discard, .abandon]
        case .review: returning ? [.keep, .undo] : [.keep, .undo, .recycle]
        case .undoing, .recycling: [.resume, .keep]
        }
    }

    init(source: FolderAnchor, destination: FolderAnchor, original: FolderLink?,
         manifest: TreeManifest, available: Int64) throws {
        id = UUID()
        returning = original != nil
        usesFolder = original?.isFolder ?? true
        originalLink = original
        self.source = source
        self.destination = destination
        parent = try original?.parent ?? FolderAnchor(folder: source.url.deletingLastPathComponent())
        name = original?.name ?? source.url.lastPathComponent
        try FolderLink.validate(name)
        guard !source.contains(destination), source.path != source.mountPath,
              !source.contains(try FolderAnchor(folder: FileManager.default.homeDirectoryForCurrentUser)),
              !source.contains(parent) else { throw LinkProblem.recursiveLink }
        let directory = try parent.open()
        guard let current = try directory.childID(name) else { throw LinkProblem.moved }
        initialID = current
        if let original {
            try original.inspect()
            if original.isFolder, try original.mounted() { throw LinkProblem.disconnectFirst }
        } else {
            guard initialID == source.inode else { throw LinkProblem.moved }
            guard try destination.open().childID(name) == nil else { throw LinkProblem.conflict }
        }
        bytes = manifest.bytes
        count = manifest.items.count
        fingerprint = try manifest.fingerprint()
        guard available > bytes + Int64(count) * 4096 + 1_048_576 else { throw LinkProblem.noSpace }
    }

    mutating func reserveStage() throws {
        guard phase == .copying, copyID == nil else { throw LinkProblem.invalidRequest }
        try Task.checkCancellation()
        copyID = try destination.open().makeDirectory(temporaryName, mode: 0o700)
    }

    mutating func prepare(_ manifest: TreeManifest) throws {
        _ = try source.open()
        _ = try destination.open()
        if copyID == nil { try reserveStage() }
        guard let copyID else { throw LinkProblem.recovery }
        try manifest.copy(from: source.url, to: stage, existingRoot: copyID)
        guard try TreeManifest.scan(source.url) == manifest else { throw LinkProblem.sourceChanged }
        guard try TreeManifest.scan(stage) == manifest else { throw LinkProblem.copyChanged }
        _ = try source.open()
        _ = try destination.open()
        let directory = try parent.open()
        guard try DirectoryHandle(path: stage.path).inode == copyID else { throw LinkProblem.changed }
        replacementID = returning ? copyID : try directory.makeDirectory(temporaryName, mode: 0o555)
        phase = .prepared
    }

    private func exchanged() throws -> Bool {
        let directory = try parent.open()
        let primary = try directory.childID(name)
        let other = try directory.childID(temporaryName)
        guard let replacementID else { throw LinkProblem.recovery }
        if primary == initialID && other == replacementID { return false }
        if primary == replacementID && other == initialID { return true }
        throw LinkProblem.changed
    }

    mutating func commit(into state: inout LibraryState) throws {
        let directory = try parent.open()
        let target = try destination.open()
        guard let copyID else { throw LinkProblem.recovery }
        if !returning {
            if try target.childID(temporaryName) == copyID {
                try target.rename(temporaryName, to: name)
            }
            guard try target.childID(name) == copyID else { throw LinkProblem.changed }
        }
        if try !exchanged() {
            _ = try source.open()
            let staged = returning ? stage : output
            guard try TreeManifest.scan(staged).fingerprint() == fingerprint,
                  try TreeManifest.scan(source.url).fingerprint() == fingerprint else { throw LinkProblem.changed }
            try Task.checkCancellation()
            _ = try source.open()
            _ = try destination.open()
            guard try !exchanged() else { throw LinkProblem.changed }
            try directory.rename(name, to: temporaryName, exchange: true)
        }
        guard try exchanged() else { throw LinkProblem.changed }
        if let originalLink {
            state.links.removeAll { $0.id == originalLink.id }
        } else {
            let anchor = try FolderAnchor(folder: output)
            guard anchor.inode == copyID, anchor.volumeID == destination.volumeID else { throw LinkProblem.changed }
            var link = try FolderLink(source: anchor, parent: parent, name: name, id: id)
            if usesFolder == true { link.directoryID = replacementID }
            try link.inspect()
            state.links.append(link)
            installedLink = link
        }
        phase = .review
    }

    mutating func beginUndo() { phase = .undoing }
    mutating func beginRecycle() { phase = .recycling }

    func verifyReview() throws {
        guard try exchanged() else { throw LinkProblem.changed }
        _ = try destination.open()
        if returning { _ = try source.open() }
        try installedLink?.inspect()
        guard try TreeManifest.scan(output).fingerprint() == fingerprint,
              try TreeManifest.scan(backup).fingerprint() == fingerprint else { throw LinkProblem.changed }
    }

    func undo(into state: inout LibraryState) throws {
        if try exchanged() {
            try verifyReview()
            try parent.open().rename(name, to: temporaryName, exchange: true)
        }
        guard try !exchanged() else { throw LinkProblem.changed }
        if let originalLink {
            try originalLink.inspect()
            state.links.append(originalLink)
        } else {
            _ = try source.open()
            state.links.removeAll { $0.id == id }
        }
    }

    func recycle() throws {
        guard !returning else { throw LinkProblem.invalidRequest }
        try installedLink?.inspect()
        if try parent.open().childID(temporaryName) == nil { return }
        try verifyReview()
        try FileManager.default.trashItem(at: backup, resultingItemURL: nil)
    }

    func validateAbandon() throws {
        _ = try source.open()
        if phase == .prepared, try exchanged() { throw LinkProblem.recovery }
    }

    public var incompleteCopy: URL? {
        guard phase == .copying || phase == .prepared, let copyID,
              (try? parent.open().childID(name)) == initialID,
              let handle = try? destination.open() else { return nil }
        if (try? handle.childID(temporaryName)) == copyID { return stage }
        if !returning, (try? handle.childID(name)) == copyID { return output }
        return nil
    }

    /// Trash a verified working copy before the swap, never the source.
    /// Re-evaluate the exact path and inode even after showing the preview.
    func discardCopy(preview: Bool) throws {
        try validateAbandon()
        guard let copyID, let candidate = incompleteCopy,
              try parent.open().childID(name) == initialID,
              try DirectoryHandle(path: candidate.path).inode == copyID
        else { throw LinkProblem.changed }
        let original = try TreeManifest.scan(source.url)
        guard try original.fingerprint() == fingerprint else { throw LinkProblem.sourceChanged }
        let partial = try TreeManifest.scan(candidate)
        let byName = Dictionary(grouping: original.items, by: \.path)
        for item in partial.items {
            guard let matches = byName[item.path], matches.count == 1, let file = matches.first,
                  file.directory == item.directory, item.bytes <= file.bytes
            else { throw LinkProblem.copyChanged }
            let expected = item.bytes == file.bytes ? file.digest :
                try TreeManifest.stream(source.url.appendingPathComponent(file.path), limit: item.bytes)
            guard item.digest == expected else { throw LinkProblem.copyChanged }
        }
        guard !preview else { return }
        guard try source.open().inode == source.inode, incompleteCopy == candidate,
              try parent.open().childID(name) == initialID,
              try TreeManifest.scan(candidate) == partial,
              try TreeManifest.scan(source.url) == original, incompleteCopy == candidate else { throw LinkProblem.changed }
        try FileManager.default.trashItem(at: candidate, resultingItemURL: nil)
    }

    func clearUnusedDirectory(after action: TransferAction) throws {
        guard usesFolder == true else { return }
        let expected: UInt64?
        if returning && (action == .keep || phase == .undoing) {
            guard action == .keep else { return }
            expected = initialID
        } else if !returning && (phase == .undoing || action == .discard || action == .abandon) {
            expected = replacementID
        } else { return }
        let handle = try parent.open()
        if let expected, try handle.childID(temporaryName) == expected {
            try handle.removeEmpty(temporaryName, inode: expected)
        }
    }

    func validateKeep() throws {
        // After undo crossed its swap boundary, finish the journal instead.
        if phase == .undoing, try !exchanged() { throw LinkProblem.recovery }
        if phase == .recycling { try installedLink?.inspect() }
    }
}

public enum TransferAction: String, CaseIterable, Sendable {
    case resume, keep, recycle, undo, abandon, discard
}

extension LinkLibrary {
    public func move(_ source: URL, to destination: URL, preview: Bool = false,
                     expecting: String? = nil) throws -> Transfer {
        var metadata = stat()
        guard lstat(source.path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFDIR
        else { throw LinkProblem.unsafeTree }
        return try start(source: FolderAnchor(folder: source), destination: FolderAnchor(folder: destination),
                         original: nil, preview: preview, expecting: expecting)
    }

    public func bringBack(_ id: UUID, preview: Bool = false, expecting: String? = nil) throws -> Transfer {
        let link = try read().link(id)
        try link.inspect()
        return try start(source: link.source, destination: link.parent, original: link, preview: preview,
                         expecting: expecting)
    }

    private func start(source: FolderAnchor, destination: FolderAnchor, original: FolderLink?,
                       preview: Bool, expecting: String?) throws -> Transfer {
        try locked(preview: preview) {
            var state = try read()
            try state.requireIdle()
            if let original { guard try state.link(original.id) == original else { throw LinkProblem.changed } }
            var libraryRoot = folder
            while !FileManager.default.fileExists(atPath: libraryRoot.path), libraryRoot.path != "/" {
                libraryRoot.deleteLastPathComponent()
            }
            guard !source.contains(destination), source.path != source.mountPath,
                  !source.contains(try FolderAnchor(folder: FileManager.default.homeDirectoryForCurrentUser)),
                  !source.contains(try FolderAnchor(folder: libraryRoot)),
                  !(state.images ?? []).contains(where: {
                      source.contains($0.imageDirectory) || source.contains($0.parent) ||
                      source.path == $0.url.path || $0.encloses(source) || $0.encloses(destination)
                  }),
                  !state.links.contains(where: {
                      $0.id != original?.id && (source.contains($0.parent) || source.contains($0.source) ||
                          ($0.isFolder && (source.url.pathComponents.starts(with: $0.url.pathComponents) ||
                              destination.url.pathComponents.starts(with: $0.url.pathComponents))))
                  }), !(state.collections ?? []).contains(where: {
                      source.contains($0.source) || source.contains($0.parent) || $0.parent.contains(destination)
                  }) else { throw LinkProblem.unsafeTree }
            for anchor in [source, destination] {
                _ = try anchor.open()
                var disk = statfs()
                guard statfs(anchor.path, &disk) == 0,
                      withUnsafeBytes(of: disk.f_fstypename, { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }) == "apfs",
                      disk.f_flags & UInt32(MNT_RDONLY) == 0 else { throw LinkProblem.unsupportedVolume }
            }
            let manifest = try TreeManifest.scan(source.url)
            let capacity = try destination.url.resourceValues(forKeys: [.volumeAvailableCapacityKey])
            var job = try Transfer(source: source, destination: destination, original: original,
                                   manifest: manifest, available: Int64(capacity.volumeAvailableCapacity ?? 0))
            if let expecting, try job.planID() != expecting { throw LinkProblem.changed }
            if preview { return job }
            state.transfer = job
            try save(state)
            try job.reserveStage()
            state.transfer = job
            try save(state)
            try job.prepare(manifest)
            state.transfer = job
            try save(state)
            try job.commit(into: &state)
            state.transfer = job
            try save(state)
            return job
        }
    }

    public func resolve(_ id: UUID, action: TransferAction, preview: Bool = false) throws {
        try locked(preview: preview) {
            var state = try read()
            guard var job = state.transfer, job.id == id else { throw LinkProblem.notFound }
            switch (action, job.phase) {
            case (.resume, .prepared):
                if preview { return }
                try job.commit(into: &state)
                state.transfer = job
                try save(state)
                return
            case (.undo, .review), (.resume, .undoing):
                if job.phase == .review { try job.verifyReview() }
                if preview { return }
                job.beginUndo()
                state.transfer = job
                try save(state)
                try job.undo(into: &state)
            case (.recycle, .review) where !job.returning, (.resume, .recycling):
                if job.phase == .review { try job.verifyReview() }
                if preview { return }
                job.beginRecycle()
                state.transfer = job
                try save(state)
                try job.recycle()
            case (.abandon, .copying), (.abandon, .prepared):
                try job.validateAbandon()
            case (.discard, .copying), (.discard, .prepared):
                try job.discardCopy(preview: preview)
            case (.keep, .review), (.keep, .undoing), (.keep, .recycling):
                try job.validateKeep()
            default: throw LinkProblem.invalidRequest
            }
            guard !preview else { return }
            if job.returning, action == .keep, let link = job.originalLink { try discardIndex(link.id) }
            state.transfer = nil
            try save(state)
            try job.clearUnusedDirectory(after: action)
        }
    }
}
