import CryptoKit
import Darwin
import Foundation

/// A mount must be traceable to this particular directory, even if a different
/// drive later reuses the same path. Shared with the filesystem extension.
enum MountIdentity {
    static func uuid(device: dev_t, inode: ino_t) -> UUID {
        let data = Data("com.ismetalp.FolderPier.fs/\(device)/\(inode)".utf8)
        var bytes = Array(SHA256.hash(data: data).prefix(16))
        bytes[6] = 0x80 | (bytes[6] & 15)
        bytes[8] = 0x80 | (bytes[8] & 63)
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}
