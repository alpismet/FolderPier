import CryptoKit
import Darwin
import Foundation

struct TreeManifest: Equatable, Sendable {
    struct Item: Equatable, Codable, Sendable {
        let path: String
        let directory: Bool
        let bytes: Int64
        let permissions: UInt16
        let modified: Int
        let attributes: [String: Data]
        let digest: Data
    }

    var items: [Item] = []
    var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    func fingerprint() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try Data(SHA256.hash(data: encoder.encode(items)))
    }

    static func scan(_ root: URL) throws -> Self {
        var result = Self()
        let volume = try root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        guard let volume else { throw LinkProblem.unsupportedVolume }
        var pending = [(root, "")]
        while let (url, relative) = pending.popLast() {
            try Task.checkCancellation()
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw LinkProblem.inaccessible }
            let type = info.st_mode & S_IFMT
            let directory = type == S_IFDIR
            guard directory || (type == S_IFREG && info.st_nlink == 1),
                  info.st_uid == geteuid(), info.st_mode & 0o7000 == 0,
                  info.st_flags & UInt32(UF_IMMUTABLE | UF_APPEND | SF_IMMUTABLE | SF_APPEND) == 0
            else { throw LinkProblem.unsafeTree }
            let keys = try url.resourceValues(forKeys: [.volumeUUIDStringKey, .isPackageKey])
            guard keys.volumeUUIDString == volume, !(directory && keys.isPackage == true)
            else { throw LinkProblem.unsafeTree }
            try checkACL(url)
            let hash = directory ? Data() : try stream(url)
            let item = Item(path: relative.precomposedStringWithCanonicalMapping, directory: directory,
                            bytes: directory ? 0 : info.st_size, permissions: info.st_mode & 0o777,
                            modified: directory ? 0 : info.st_mtimespec.tv_sec,
                            attributes: try attributeHashes(url), digest: hash)
            result.items.append(item)
            if directory {
                let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                for child in children.sorted(by: { $0.path < $1.path }) {
                    let childPath = relative.isEmpty ? child.lastPathComponent : relative + "/" + child.lastPathComponent
                    pending.append((child, childPath))
                }
            }
        }
        return result
    }

    func copy(from root: URL, to stage: URL, existingRoot: UInt64? = nil) throws {
        if let existingRoot {
            guard try DirectoryHandle(path: stage.path).inode == existingRoot,
                  try FileManager.default.contentsOfDirectory(atPath: stage.path).isEmpty
            else { throw LinkProblem.changed }
        }
        for item in items {
            try Task.checkCancellation()
            if item.path.isEmpty && existingRoot != nil { continue }
            let source = root.appendingPathComponent(item.path)
            let target = stage.appendingPathComponent(item.path)
            if item.directory {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
            } else {
                let fd = Darwin.open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
                guard fd >= 0 else { throw LinkProblem.inaccessible }
                let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                defer { try? output.close() }
                guard try Self.stream(source, into: output) == item.digest else { throw LinkProblem.changed }
                try output.synchronize()
            }
        }
        // Restore metadata last so read-only directories can be populated first.
        for item in items.reversed() {
            try Task.checkCancellation()
            let source = root.appendingPathComponent(item.path)
            let target = stage.appendingPathComponent(item.path)
            guard copyfile(source.path, target.path, nil, copyfile_flags_t(COPYFILE_METADATA | COPYFILE_NOFOLLOW)) == 0
            else { throw LinkProblem.inaccessible }
        }
    }

    static func stream(_ url: URL, into output: FileHandle? = nil, limit: Int64 = .max) throws -> Data {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw LinkProblem.inaccessible }
        let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? input.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw LinkProblem.unsafeTree }
        var hash = SHA256()
        var remaining = limit
        while remaining > 0, let data = try input.read(upToCount: Int(min(1024 * 1024, remaining))), !data.isEmpty {
            remaining -= Int64(data.count)
            try Task.checkCancellation()
            hash.update(data: data)
            try output?.write(contentsOf: data)
        }
        return Data(hash.finalize())
    }

    private static func checkACL(_ url: URL) throws {
        guard let acl = acl_get_file(url.path, ACL_TYPE_EXTENDED) else {
            if errno == ENOENT { return }
            throw LinkProblem.inaccessible
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        if acl_get_entry(acl, Int32(ACL_FIRST_ENTRY.rawValue), &entry) == 0 { throw LinkProblem.unsafeTree }
    }

    private static func attributeHashes(_ url: URL) throws -> [String: Data] {
        let length = listxattr(url.path, nil, 0, XATTR_NOFOLLOW)
        guard length >= 0 else { throw LinkProblem.inaccessible }
        if length == 0 { return [:] }
        var names = [CChar](repeating: 0, count: length)
        guard listxattr(url.path, &names, length, XATTR_NOFOLLOW) == length else { throw LinkProblem.changed }
        var result: [String: Data] = [:]
        for raw in names.split(separator: 0) {
            let name = String(decoding: raw.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            // macOS may add or regenerate these per-object access records on
            // copy. Never strip them. Verify all portable attributes normally.
            if name == "com.apple.macl" || name == "com.apple.provenance" { continue }
            let size = getxattr(url.path, name, nil, 0, 0, XATTR_NOFOLLOW)
            guard (0...16_777_216).contains(size) else { throw LinkProblem.unsafeTree }
            var value = Data(count: size)
            let read = value.withUnsafeMutableBytes { bytes in
                getxattr(url.path, name, bytes.baseAddress, size, 0, XATTR_NOFOLLOW)
            }
            guard read == size else { throw LinkProblem.changed }
            result[name] = Data(SHA256.hash(data: value))
        }
        return result
    }
}
