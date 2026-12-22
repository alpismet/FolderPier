import Darwin
import Foundation

/// Pin the checked parent directory while inspecting or creating a child.
/// Neither operation follows the final component of the link path.
final class DirectoryHandle {
    private let descriptor: Int32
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

    func link(name: String, target: String) throws {
        // symlinkat fails atomically on any existing entry, including a dangling symlink.
        guard symlinkat(target, descriptor, name) == 0 else {
            throw errno == EEXIST ? LinkProblem.conflict : LinkProblem.inaccessible
        }
    }
}
