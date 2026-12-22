import Darwin
import Foundation

/// Pin the checked parent directory while inspecting or creating a child.
/// Neither operation follows the final component of the link path.
final class DirectoryHandle {
    let descriptor: Int32
    let inode: UInt64

    init(path: String) throws {
        let fd = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            throw (errno == ENOENT || errno == ENOTDIR || errno == ELOOP)
                ? LinkProblem.moved : LinkProblem.inaccessible
        }
        var metadata = stat()
        guard fstat(fd, &metadata) == 0 else {
            close(fd)
            throw LinkProblem.inaccessible
        }
        descriptor = fd
        inode = metadata.st_ino
    }

    deinit { close(descriptor) }

    func childID(_ name: String) throws -> UInt64? {
        try FolderLink.validate(name)
        var metadata = stat()
        if fstatat(descriptor, name, &metadata, AT_SYMLINK_NOFOLLOW) == 0 { return metadata.st_ino }
        guard errno == ENOENT else { throw LinkProblem.inaccessible }
        return nil
    }

    func rename(_ name: String, to newName: String, exchange: Bool = false) throws {
        try FolderLink.validate(name)
        try FolderLink.validate(newName)
        let flags = UInt32(exchange ? RENAME_SWAP : RENAME_EXCL)
        guard renameatx_np(descriptor, name, descriptor, newName, flags) == 0 else {
            throw errno == EEXIST ? LinkProblem.conflict : LinkProblem.inaccessible
        }
    }

    func makeDirectory(_ name: String, mode: mode_t) throws -> UInt64 {
        try FolderLink.validate(name)
        guard mkdirat(descriptor, name, mode) == 0 else {
            throw errno == EEXIST ? LinkProblem.conflict : LinkProblem.inaccessible
        }
        guard let inode = try childID(name) else { throw LinkProblem.changed }
        return inode
    }

    func removeEmpty(_ name: String, inode: UInt64) throws {
        guard try childID(name) == inode,
              unlinkat(descriptor, name, AT_REMOVEDIR) == 0 else { throw LinkProblem.conflict }
    }

    func destination(of name: String) throws -> String {
        var buffer = [UInt8](repeating: 0, count: Int(PATH_MAX))
        let count = readlinkat(descriptor, name, &buffer, buffer.count)
        guard count >= 0 else {
            switch errno {
            case ENOENT: throw LinkProblem.missingLink
            case EINVAL: throw LinkProblem.conflict
            default: throw LinkProblem.inaccessible
            }
        }
        guard count < buffer.count, let path = String(bytes: buffer.prefix(count), encoding: .utf8)
        else { throw LinkProblem.conflict }
        return path
    }
}
