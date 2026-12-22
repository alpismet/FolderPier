import Darwin
import Foundation

public struct ImageFolder: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let parent: FolderAnchor
    public let name: String
    public let imageDirectory: FolderAnchor
    public let file: String
    let imageID: UInt64
    var folderID: UInt64?
    public private(set) var volumeID: String?
    public private(set) var captured: Date?
    public private(set) var count = 0
    public private(set) var showDrive = false
    // Both sides of the atomic exchange are recorded before it starts.
    // A restart can recognize the catalog even if the final save failed.
    struct Replacement: Codable, Hashable, Sendable {
        let inode: UInt64
        let captured: Date
        let count: Int
    }
    var replacement: Replacement?

    mutating func reconcileCatalog() {
        guard let change = replacement, let current = try? parent.open().childID(name) else { return }
        if current == change.inode {
            folderID = change.inode
            captured = change.captured
            count = change.count
        } else if current != folderID { return }
        replacement = nil
    }

    public var url: URL { parent.url.appendingPathComponent(name, isDirectory: true) }
    public var image: URL { imageDirectory.url.appendingPathComponent(file, isDirectory: false) }

    public init(image: URL, parent: URL, name: String) throws {
        try FolderLink.validate(name)
        try FolderLink.validate(image.lastPathComponent)
        guard image.isFileURL, image.pathExtension.lowercased() == "sparseimage",
              !name.hasPrefix(".") else { throw LinkProblem.invalidRequest }
        self.id = UUID()
        self.parent = try FolderAnchor(folder: parent)
        self.name = name
        self.imageDirectory = try FolderAnchor(folder: image.deletingLastPathComponent())
        self.file = image.lastPathComponent
        guard let inode = try imageDirectory.open().childID(file) else { throw LinkProblem.inaccessible }
        self.imageID = inode
        try verifyImage()
    }

    func encloses(_ folder: FolderAnchor) -> Bool {
        folder.url.pathComponents.starts(with: url.pathComponents)
    }

    func verifyImage() throws {
        var attr = stat()
        guard try imageDirectory.open().childID(file) == imageID,
              lstat(image.path, &attr) == 0, attr.st_ino == imageID, attr.st_mode & S_IFMT == S_IFREG,
              attr.st_uid == geteuid(), attr.st_nlink == 1 else { throw LinkProblem.changed }
    }

    // Finder owns the Tags column. Apply just one namespaced tag to the
    // managed root, preserving unrelated tags and leaving children untouched.
    private func driveTag(on root: URL, visible: Bool) throws {
        var target = root
        let label = "FolderPier · " + imageDirectory.volumeName
        var tags = try target.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        if tags.contains(label) == visible { return }
        if visible { tags.append(label) } else { tags.removeAll { $0 == label } }
        try (target as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
        target.removeAllCachedResourceValues()
        guard try (target.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []).contains(label) == visible
        else { throw LinkProblem.inaccessible }
    }

    mutating func setDrive(_ visible: Bool, preview: Bool) throws {
        if try local() {
            try ImageCatalog.verify(url, id: id, parent: parent)
            if !preview { try tagCatalog(url, visible: visible) }
        } else {
            _ = try online()
            if !preview { try driveTag(on: url, visible: visible) }
        }
        showDrive = visible
    }

    private func tagCatalog(_ catalog: URL, visible: Bool) throws {
        let handle = try DirectoryHandle(path: catalog.path)
        guard fchmod(handle.descriptor, 0o755) == 0 else { throw LinkProblem.inaccessible }
        do {
            try driveTag(on: catalog, visible: visible)
        } catch {
            _ = fchmod(handle.descriptor, 0o555)
            throw error
        }
        guard fchmod(handle.descriptor, 0o555) == 0 else { throw LinkProblem.inaccessible }
    }

    func local() throws -> Bool {
        let handle = try parent.open()
        guard let folderID, try handle.childID(name) != nil else { throw LinkProblem.moved }
        let current = try FolderAnchor(folder: url)
        guard current.path == url.path else { throw LinkProblem.changed }
        if current.volumeID != parent.volumeID { return false }
        guard current.inode == folderID else { throw LinkProblem.changed }
        return true
    }

    func online() throws -> FolderAnchor {
        guard try !local() else { throw LinkProblem.offline }
        try verifyImage()
        guard let volumeID else { throw LinkProblem.storage }
        return try ImageDisk.verify(image, at: url, volumeID: volumeID)
    }

    mutating func register() throws {
        try verifyImage()
        let probe = parent.url.appendingPathComponent(".folderpier-probe-" + UUID().uuidString)
        // The system creates this temporary mount point and removes it on detach.
        let root = try ImageDisk.mount(image, at: probe, readOnly: true)
        let index: OfflineIndex
        do {
            index = try OfflineIndex.scan(root, id: id)
        } catch {
            try ImageDisk.detach(image, at: probe, id: root.volumeID)
            throw error
        }
        try ImageDisk.detach(image, at: probe, id: root.volumeID)
        volumeID = root.volumeID
        let prepared = try ImageCatalog.prepare(index, under: parent)
        let handle = try parent.open()
        guard let inode = try handle.childID(prepared.lastPathComponent) else { throw LinkProblem.changed }
        defer { ImageCatalog.discardIfOwned(prepared, id: id, parent: parent, inode: inode) }
        folderID = inode
        try handle.rename(prepared.lastPathComponent, to: name)
        captured = index.captured
        count = index.items.count
    }

    func connect(preview: Bool) throws {
        guard try local() else { throw LinkProblem.conflict }
        try verifyImage()
        try ImageCatalog.verify(url, id: id, parent: parent)
        if preview { return try ImageDisk.requireDetached(image) }
        guard try local() else { throw LinkProblem.changed }
        let root = try ImageDisk.mount(image, at: url, readOnly: false)
        guard root.volumeID == volumeID else {
            try ImageDisk.detach(image, at: url, id: root.volumeID)
            throw LinkProblem.differentVolume
        }
        do {
            try FolderMark.set(on: url, connected: true)
            try driveTag(on: url, visible: showDrive)
        } catch {
            try ImageDisk.detach(image, at: url, id: root.volumeID)
            throw error
        }
    }

    mutating func disconnect(preview: Bool, checkpoint: (ImageFolder) throws -> Void) throws {
        let current = try online()
        let index = try OfflineIndex.scan(current, id: id)
        guard !preview else { return }
        guard let previous = folderID else { throw LinkProblem.storage }
        let prepared = try ImageCatalog.prepare(index, under: parent)
        let handle = try parent.open()
        guard let updated = try handle.childID(prepared.lastPathComponent) else { throw LinkProblem.changed }
        var retired = updated
        defer { ImageCatalog.discardIfOwned(prepared, id: id, parent: parent, inode: retired) }
        if showDrive { try tagCatalog(prepared, visible: true) }
        try ImageDisk.detach(image, at: url, id: current.volumeID)
        guard try local() else { throw LinkProblem.changed }
        try ImageCatalog.verify(url, id: id, parent: parent)
        replacement = Replacement(inode: updated, captured: index.captured, count: index.items.count)
        try checkpoint(self)
        guard try handle.childID(name) == previous,
              try handle.childID(prepared.lastPathComponent) == updated else { throw LinkProblem.changed }
        try handle.rename(prepared.lastPathComponent, to: name, exchange: true)
        retired = previous
        reconcileCatalog()
        guard folderID == updated else { throw LinkProblem.changed }
    }
}

public struct ImageEntry: Identifiable, Encodable, Sendable {
    public var id: UUID { folder.id }
    public let folder: ImageFolder
    public let problem: LinkProblem?
    public let sourceAvailable: Bool
    init(_ folder: ImageFolder) {
        self.folder = folder
        sourceAvailable = (try? folder.verifyImage()) != nil
        do {
            _ = try folder.online()
            problem = nil
        } catch { problem = error as? LinkProblem ?? .inaccessible }
    }
}

public enum ImageAction: String, Sendable { case connect, disconnect, showDrive, hideDrive, forget }

extension LinkLibrary {
    public func addImage(_ entry: ImageFolder, preview: Bool = false) throws -> ImageFolder {
        try locked(preview: preview) {
            var state = try read()
            try state.requireIdle()
            var folder = entry
            try folder.verifyImage()
            try ImageDisk.requireDetached(folder.image)
            guard folder.volumeID == nil, try folder.parent.open().childID(folder.name) == nil,
                  !(state.images ?? []).contains(where: {
                      $0.image == folder.image || $0.url == folder.url ||
                      $0.encloses(folder.parent) || $0.encloses(folder.imageDirectory)
                  }),
                  !(state.collections ?? []).contains(where: {
                      $0.parent.contains(folder.parent) || $0.source.contains(folder.parent)
                  }),
                  !state.links.contains(where: { $0.url.path == folder.url.path || $0.source.contains(folder.parent) })
            else { throw LinkProblem.conflict }
            if preview { return folder }
            try folder.register()
            state.images = (state.images ?? []) + [folder]
            try save(state)
            return folder
        }
    }

    public func image(_ id: UUID, action: ImageAction, preview: Bool = false) throws -> ImageFolder {
        try locked(preview: preview) {
            var state = try read()
            try state.requireIdle()
            guard var rows = state.images, let i = rows.firstIndex(where: { $0.id == id })
            else { throw LinkProblem.notFound }
            var item = rows[i]
            switch action {
            case .connect:
                // Persist any recovered exchange while the local inode is
                // still visible. Mounting hides it until the next eject.
                if !preview { try save(state) }
                try item.connect(preview: preview)
            case .disconnect:
                try item.disconnect(preview: preview) { pending in
                    rows[i] = pending
                    state.images = rows
                    try save(state)
                }
            case .showDrive, .hideDrive: try item.setDrive(action == .showDrive, preview: preview)
            case .forget:
                guard try item.local() else { throw LinkProblem.conflict }
                rows.remove(at: i)
            }
            if action != .forget { rows[i] = item }
            if !preview && action != .connect {
                state.images = rows
                try save(state)
            }
            return item
        }
    }

    public func reference(at file: URL) throws -> (folder: ImageFolder, bytes: Int, sourceAvailable: Bool) {
        guard file.isFileURL else { throw LinkProblem.invalidRequest }
        let ref = try ImageReference.read(file)
        guard let item = try read().images?.first(where: { $0.id == ref.folderID }),
              try item.local(), file.resolvingSymlinksInPath().path == file.standardizedFileURL.path,
              file.deletingPathExtension().standardizedFileURL.pathComponents ==
                item.url.pathComponents + ref.path.split(separator: "/").map(String.init)
        else { throw LinkProblem.notFound }
        return (item, ref.bytes, (try? item.verifyImage()) != nil)
    }
}
