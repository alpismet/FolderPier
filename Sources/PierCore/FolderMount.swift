import Darwin
import Foundation
#if canImport(FSKit)
import FSKit
#endif

public enum FolderMount {
    public struct Status: Encodable, Sendable {
        public let enabled: Bool
        public let embeddedProfile: Bool
        public let problem: LinkProblem?

        init(enabled: Bool, embeddedProfile: Bool) {
            self.enabled = enabled
            self.embeddedProfile = embeddedProfile
            problem = !embeddedProfile ? .profileRequired : (enabled ? nil : .extensionRequired)
        }
    }

    /// The switch can be on even when macOS refuses to launch an unprovisioned module.
    /// Both the GUI and its helper use the same embedded extension.
    public static func status() async -> Status {
        var enabled = false
        #if canImport(FSKit)
        if #available(macOS 26, *) {
            let modules = try? await FSClient.shared.installedExtensions
            enabled = modules?.contains {
                $0.bundleIdentifier == "com.ismetalp.FolderPier.FileSystem" && $0.isEnabled
            } == true
        }
        #endif
        let contents = Bundle.main.executableURL?.resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent()
        let profile = contents?.appendingPathComponent(
            "Extensions/FolderPierFS.appex/Contents/embedded.provisionprofile"
        )
        return Status(enabled: enabled, embeddedProfile: profile.map {
            FileManager.default.isReadableFile(atPath: $0.path)
        } ?? false)
    }

    static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LinkProblem.mountFailed }
    }
}

extension FolderLink {
    /// A disconnected project directory must be ours and empty. Never hide a
    /// local addition or mistake a volume mounted by another app for ours.
    func mounted() throws -> Bool {
        guard let directoryID else { throw LinkProblem.invalidRequest }
        let directory = try parent.open()
        guard try directory.childID(name) != nil else { throw LinkProblem.missingLink }
        var root = stat(), base = stat()
        guard fstat(directory.descriptor, &base) == 0,
              fstatat(directory.descriptor, name, &root, AT_SYMLINK_NOFOLLOW) == 0,
              root.st_mode & S_IFMT == S_IFDIR else { throw LinkProblem.conflict }
        if root.st_dev == base.st_dev {
            guard root.st_ino == directoryID,
                  try FileManager.default.contentsOfDirectory(atPath: url.path).isEmpty
            else { throw LinkProblem.conflict }
            return false
        }
        var disk = statfs(), original = stat()
        let handle = try source.open()
        guard fstat(handle.descriptor, &original) == 0,
              statfs(url.path, &disk) == 0, disk.f_flags & UInt32(MNT_DONTBROWSE) != 0,
              let volume = try url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString,
              UUID(uuidString: volume) == MountIdentity.uuid(device: original.st_dev, inode: original.st_ino)
        else { throw LinkProblem.differentVolume }
        return true
    }

    func connect() throws {
        _ = try source.open()
        guard try !mounted() else { return }
        try FolderMount.run("/sbin/mount", ["-t", "folderpier", "-o", "nobrowse,nodev,nosuid", source.path, url.path])
        guard try mounted() else { throw LinkProblem.mountFailed }
    }

    func disconnect() throws {
        guard try mounted() else { return }
        try FolderMount.run("/sbin/umount", [url.path])
        guard try !mounted() else { throw LinkProblem.mountFailed }
    }

    func removePresentation(preview: Bool) throws {
        let handle = try parent.open()
        guard let found = try handle.childID(name) else { return }
        if let directoryID {
            guard try !mounted() else { throw LinkProblem.disconnectFirst }
            if !preview { try handle.removeEmpty(name, inode: directoryID) }
        } else {
            // Validate the link itself, even when the source disk is absent.
            guard try handle.destination(of: name) == source.path else { throw LinkProblem.conflict }
            guard !preview else { return }
            guard try handle.childID(name) == found,
                  try handle.destination(of: name) == source.path else { throw LinkProblem.changed }
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }
}

extension LinkLibrary {
    public func setMounted(_ id: UUID, connected: Bool, preview: Bool = false) async throws {
        if connected && !preview {
            if let problem = await FolderMount.status().problem { throw problem }
        }
        try locked(preview: preview) {
            let state = try read()
            try state.requireIdle()
            let link = try state.link(id)
            let current = try link.mounted()
            if connected { _ = try link.source.open() }
            guard current != connected, !preview else { return }
            if connected { try link.connect() } else { try link.disconnect() }
        }
    }

    /// Show an existing source. In library mode only the empty, read-only
    /// project location is reserved until the user connects in Finder.
    public func show(_ proposal: FolderLink, connect: Bool, preview: Bool = false) async throws -> FolderLink {
        if connect && !preview {
            if let problem = await FolderMount.status().problem { throw problem }
        }
        return try locked(preview: preview) {
            var state = try read()
            try state.validateNew(proposal)
            _ = try proposal.source.open()
            let directory = try proposal.parent.open()
            guard try directory.childID(proposal.name) == nil else { throw LinkProblem.conflict }
            if preview { return proposal }
            var item = proposal
            let inode = try directory.makeDirectory(item.name, mode: 0o555)
            item.directoryID = inode
            state.links.append(item)
            do {
                try save(state)
                if connect { try item.connect() }
            } catch {
                if (try? item.mounted()) == false {
                    try directory.removeEmpty(item.name, inode: inode)
                    state.links.removeAll { $0.id == item.id }
                    try save(state)
                }
                throw error
            }
            return item
        }
    }
}
