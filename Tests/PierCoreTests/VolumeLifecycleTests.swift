import Foundation
import XCTest
@testable import PierCore

@MainActor
final class VolumeLifecycleTests: XCTestCase {
    private func diskImage(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "hdiutil", code: Int(process.terminationStatus))
        }
    }

    /// The mount point is unique to this test. Never detach a user's drive.
    func testEjectWrongDiskAndReconnect() async throws {
        guard ProcessInfo.processInfo.environment["FOLDERPIER_TEST_IMAGES"] == "1" else {
            throw XCTSkip("Set FOLDERPIER_TEST_IMAGES=1 to run the disk image test")
        }
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let mount = root.appendingPathComponent("Mounted", isDirectory: true)
        let local = root.appendingPathComponent("Local", isDirectory: true)
        let library = LinkLibrary(folder: root.appendingPathComponent("Library"))
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        var attached = false
        defer {
            if attached {
                do {
                    try diskImage(["detach", mount.path])
                    attached = false
                } catch {
                    XCTFail("Could not detach the test image at \(mount.path)")
                }
            }
            if !attached { try? files.removeItem(at: root) }
        }
        try files.createDirectory(at: local, withIntermediateDirectories: false)
        let first = root.appendingPathComponent("a.dmg")
        let second = root.appendingPathComponent("b.dmg")
        for image in [first, second] {
            try diskImage(["create", "-size", "64m", "-fs", "APFS", "-volname", "PierTest", image.path])
        }
        func attach(_ image: URL) throws {
            try diskImage(["attach", image.path, "-nobrowse", "-mountpoint", mount.path])
            attached = true
        }
        func detach() throws {
            try diskImage(["detach", mount.path])
            attached = false
        }
        try attach(first)
        let source = mount.appendingPathComponent("Media")
        try files.createDirectory(at: source, withIntermediateDirectories: false)
        let link = try FolderLink(source: FolderAnchor(folder: source),
                                  parent: FolderAnchor(folder: local), name: "Footage")
        try await library.add(link)
        XCTAssertNil(Entry(link).problem)
        try detach()
        let offline = try await library.entries()
        XCTAssertEqual(offline.first?.problem, .offline)
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: link.url.path), link.source.path)
        try attach(second)
        try files.createDirectory(at: source, withIntermediateDirectories: false)
        XCTAssertEqual(Entry(link).problem, .differentVolume)
        try detach()
        try attach(first)
        let available = try await library.entries()
        XCTAssertEqual(available.map(\.id), [link.id])
        XCTAssertNil(available.first?.problem)
        try detach()
    }
}
