import Darwin
import Foundation

/// Only user-selected, single-volume image files. No raw device input, force
/// ejection, global Finder preferences or privileged mount helpers.
enum ImageDisk {
    private static func run(_ arguments: [String], diskutil: Bool = false) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: diskutil ? "/usr/sbin/diskutil" : "/usr/bin/hdiutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LinkProblem.inaccessible }
        return data
    }

    static func verify(_ image: URL, at url: URL, volumeID: String? = nil) throws -> FolderAnchor {
        try verifiedMount(image, at: url, volumeID: volumeID).anchor
    }

    private static func verifiedMount(_ image: URL, at url: URL, volumeID: String?) throws
        -> (anchor: FolderAnchor, device: String) {
        let anchor = try FolderAnchor(folder: url)
        guard URL(fileURLWithPath: anchor.mountPath).standardizedFileURL.path == url.standardizedFileURL.path,
              anchor.path == url.standardizedFileURL.path,
              volumeID == nil || anchor.volumeID == volumeID else { throw LinkProblem.differentVolume }
        var disk = statfs()
        guard statfs(url.path, &disk) == 0,
              withUnsafeBytes(of: disk.f_fstypename, { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }) == "apfs",
              disk.f_flags & UInt32(MNT_DONTBROWSE) != 0 else { throw LinkProblem.unsupportedVolume }
        let device = withUnsafeBytes(of: disk.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        try checkMapping(image, at: url, device: device)
        return (anchor, device)
    }

    private static func attachments(for image: URL) throws -> [[String: Any]] {
        let data = try run(["info", "-plist"])
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let images = info["images"] as? [[String: Any]] else { throw LinkProblem.inaccessible }
        return images.filter { row in
            guard let path = row["image-path"] as? String else { return false }
            return URL(fileURLWithPath: path).standardizedFileURL.path == image.standardizedFileURL.path
        }
    }

    static func requireDetached(_ image: URL) throws {
        guard try attachments(for: image).isEmpty else { throw LinkProblem.busy }
    }

    private static func checkMapping(_ image: URL, at url: URL, device: String) throws {
        let matches = try attachments(for: image)
        guard matches.count == 1, let entities = matches[0]["system-entities"] as? [[String: Any]],
              entities.filter({ $0["mount-point"] != nil }).count == 1,
              entities.contains(where: {
                  guard let path = $0["mount-point"] as? String else { return false }
                  return URL(fileURLWithPath: path).standardizedFileURL.path == url.standardizedFileURL.path
                    && $0["dev-entry"] as? String == device
              }) else { throw LinkProblem.differentVolume }
    }

    static func mount(_ image: URL, at target: URL, readOnly: Bool) throws -> FolderAnchor {
        try requireDetached(image)
        if #available(macOS 27, *) {
            var args = ["image", "attach", "--nobrowse", "--plist", "--mountPoint", target.path]
            if readOnly { args.append("--readOnly") }
            _ = try run(args + [image.path], diskutil: true)
        } else {
            var args = ["attach", "-nobrowse", "-noautoopen", "-plist", "-mountpoint", target.path]
            if readOnly { args.append("-readonly") }
            _ = try run(args + [image.path])
        }
        do {
            return try verify(image, at: target)
        } catch {
            // Only undo the mount just created, never a pre-existing device.
            if let matches = try? attachments(for: image), matches.count == 1,
               let entities = matches[0]["system-entities"] as? [[String: Any]],
               let device = entities.first(where: { $0["mount-point"] != nil })?["dev-entry"] as? String,
               (try? checkMapping(image, at: target, device: device)) != nil {
                try? eject(verifiedDevice: device)
            }
            throw error
        }
    }

    // diskutil can resolve a decomposed mount path for info but reject the
    // same spelling for eject. Pass the device verified against the image.
    private static func eject(verifiedDevice device: String) throws {
        guard device.hasPrefix("/dev/disk") else { throw LinkProblem.differentVolume }
        if #available(macOS 27, *) {
            _ = try run(["eject", device], diskutil: true)
        } else {
            _ = try run(["detach", device])
        }
    }

    static func detach(_ image: URL, at target: URL, id: String) throws {
        let mount = try verifiedMount(image, at: target, volumeID: id)
        try eject(verifiedDevice: mount.device)
    }
}
