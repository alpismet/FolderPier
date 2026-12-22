import AppKit
import Darwin
import Foundation

/// A reference is a FolderPier document. Its real extension is never the
/// extension of the stored file, even when Finder hides the final suffix.
struct ImageReference: Codable, Equatable {
    static let suffix = "folderpieritem"
    let folderID: UUID
    let path: String
    let bytes: Int

    static func read(_ url: URL) throws -> Self {
        var attr = stat()
        guard url.pathExtension == suffix, lstat(url.path, &attr) == 0,
              attr.st_mode & S_IFMT == S_IFREG, attr.st_nlink == 1, attr.st_size <= 8192
        else { throw LinkProblem.conflict }
        let data = try Data(contentsOf: url)
        guard let value = try? JSONDecoder().decode(Self.self, from: data), value.bytes >= 0
        else { throw LinkProblem.conflict }
        return value
    }
}

enum ImageCatalog {
    private static var fm: FileManager { .default }
    private static let ownerKey = "com.ismetalp.FolderPier.catalog"

    // The library pins the root by inode. Pin nested directories as well,
    // including empty ones, so cleanup never adopts a user's new folder.
    private static func checkOwner(_ handle: DirectoryHandle, id: UUID, create: Bool = false) throws {
        let expected = Array("\(id.uuidString):\(handle.inode)".utf8)
        if create {
            let result = expected.withUnsafeBytes {
                fsetxattr(handle.descriptor, ownerKey, $0.baseAddress, $0.count, 0, XATTR_CREATE)
            }
            guard result == 0 else { throw LinkProblem.inaccessible }
        }
        var stored = [UInt8](repeating: 0, count: expected.count)
        let size = stored.withUnsafeMutableBytes {
            fgetxattr(handle.descriptor, ownerKey, $0.baseAddress, $0.count, 0, 0)
        }
        guard size == expected.count, stored == expected else { throw LinkProblem.conflict }
    }

    /// A completely new name is used for each build. Publish only after all
    /// documents, icons and permissions are in place.
    static func prepare(_ index: OfflineIndex, under parent: FolderAnchor) throws -> URL {
        _ = try parent.open()
        let root = parent.url.appendingPathComponent(".folderpier-catalog-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false,
                               attributes: [.posixPermissions: 0o700])
        let inode = try DirectoryHandle(path: root.path).inode
        var ready = false
        defer {
            if !ready { discardIfOwned(root, id: index.linkID, parent: parent, inode: inode) }
        }
        var directories = [root]
        for item in index.items {
            try Task.checkCancellation()
            let components = item.path.split(separator: "/", omittingEmptySubsequences: false)
            for name in components { try FolderLink.validate(String(name)) }
            let url = root.appendingPathComponent(item.path, isDirectory: item.directory)
            if item.directory {
                try fm.createDirectory(at: url, withIntermediateDirectories: false)
                try checkOwner(DirectoryHandle(path: url.path), id: index.linkID, create: true)
                directories.append(url)
            } else {
                let stub = url.appendingPathExtension(ImageReference.suffix)
                let document = ImageReference(folderID: index.linkID, path: item.path, bytes: item.bytes)
                let data = try JSONEncoder().encode(document)
                try data.write(to: stub, options: .withoutOverwriting)
                try fm.setAttributes([.extensionHidden: true, .posixPermissions: 0o444], ofItemAtPath: stub.path)
            }
        }
        try FolderMark.set(on: root, connected: false)
        for directory in directories.reversed() {
            try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        }
        try verify(root, id: index.linkID, parent: parent)
        ready = true
        return root
    }

    // Only delete the documents generated for this specific catalog. If
    // something arrives concurrently, rmdir fails and the directory remains.
    static func discardIfOwned(_ root: URL, id: UUID, parent: FolderAnchor, inode: UInt64) {
        guard root.deletingLastPathComponent().path == parent.path,
              root.lastPathComponent.hasPrefix(".folderpier-catalog-"),
              (try? parent.open().childID(root.lastPathComponent)) == inode,
              (try? verify(root, id: id, parent: parent)) != nil else { return }
        try? discardReferences(at: root, id: id, inode: inode, prefix: "")
    }

    private static func discardReferences(at root: URL, id: UUID, inode: UInt64, prefix: String) throws {
        let handle = try DirectoryHandle(path: root.path)
        guard handle.inode == inode else { throw LinkProblem.changed }
        if !prefix.isEmpty { try checkOwner(handle, id: id) }
        guard fchmod(handle.descriptor, 0o700) == 0 else { throw LinkProblem.inaccessible }
        for item in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            var attr = stat()
            guard lstat(item.path, &attr) == 0 else { continue }
            let name = item.lastPathComponent
            if attr.st_mode & S_IFMT == S_IFDIR {
                try discardReferences(at: item, id: id, inode: attr.st_ino, prefix: prefix + name + "/")
                continue
            }
            try verifyDocument(item, id: id, prefix: prefix)
            var current = stat()
            guard attr.st_mode & S_IFMT == S_IFREG, attr.st_nlink == 1,
                  fstatat(handle.descriptor, name, &current, AT_SYMLINK_NOFOLLOW) == 0,
                  current.st_ino == attr.st_ino, current.st_dev == attr.st_dev,
                  unlinkat(handle.descriptor, name, 0) == 0 else { throw LinkProblem.conflict }
        }
        guard rmdir(root.path) == 0 else { throw LinkProblem.conflict }
    }

    private static func verifyDocument(_ item: URL, id: UUID, prefix: String) throws {
        let name = item.lastPathComponent
        if name == ".DS_Store" || (prefix.isEmpty && name == "Icon\r") { return }
        let ref = try ImageReference.read(item)
        guard ref.folderID == id, ref.path == prefix + item.deletingPathExtension().lastPathComponent
        else { throw LinkProblem.conflict }
    }

    /// Check every child, including hidden ones. A user-added file, changed
    /// reference, symlink or nested volume must block overmounting.
    static func verify(_ root: URL, id: UUID, parent: FolderAnchor) throws {
        var pending = [(root, "")]
        while let (folder, prefix) = pending.popLast() {
            let actual = try FolderAnchor(folder: folder)
            guard actual.volumeID == parent.volumeID, actual.path == folder.standardizedFileURL.path
            else { throw LinkProblem.conflict }
            if !prefix.isEmpty { try checkOwner(actual.open(), id: id) }
            let items = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            for item in items {
                var attr = stat()
                guard lstat(item.path, &attr) == 0 else { throw LinkProblem.inaccessible }
                let name = item.lastPathComponent
                let kind = attr.st_mode & S_IFMT
                if kind == S_IFDIR {
                    pending.append((item, prefix + name + "/"))
                } else {
                    guard kind == S_IFREG && attr.st_nlink == 1 else { throw LinkProblem.conflict }
                    try verifyDocument(item, id: id, prefix: prefix)
                }
            }
        }
    }
}
