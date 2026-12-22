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
        try Data([1]).write(to: source.appendingPathComponent("clip.mov"))
        let nested = source.appendingPathComponent("Exports")
        try files.createDirectory(at: nested, withIntermediateDirectories: false)
        try Data([3]).write(to: nested.appendingPathComponent("final.mov"))
        _ = try await library.capture(link.id)
        let content = mount.appendingPathComponent("Content")
        let collection = root.appendingPathComponent("Collection")
        for folder in [content, collection] {
            try files.createDirectory(at: folder, withIntermediateDirectories: false)
        }
        try Data([2]).write(to: content.appendingPathComponent("take.mov"))
        let pair = try await library.collect(CollectionPair(source: FolderAnchor(folder: content),
                                                            parent: FolderAnchor(folder: collection)))
        let projected = collection.appendingPathComponent("take.mov")
        let target = try files.destinationOfSymbolicLink(atPath: projected.path)
        try detach()
        let offline = try await library.entries()
        XCTAssertEqual(offline.first?.problem, .offline)
        let index = try await library.index(link.id)
        XCTAssertEqual(index?.search("clip").first?.path, "clip.mov")
        XCTAssertEqual(index?.search("final").first?.path, "Exports/final.mov")
        do {
            _ = try await library.collection(pair.id, action: .automatic)
            XCTFail("An offline collection must keep its links")
        } catch { XCTAssertEqual(error as? LinkProblem, .offline) }
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: projected.path), target)
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: link.url.path), link.source.path)
        try attach(second)
        try files.createDirectory(at: source, withIntermediateDirectories: false)
        try files.createDirectory(at: content, withIntermediateDirectories: false)
        XCTAssertEqual(Entry(link).problem, .differentVolume)
        do {
            _ = try await library.collection(pair.id, action: .sync)
            XCTFail("A replacement volume cannot remove links")
        } catch { XCTAssertEqual(error as? LinkProblem, .differentVolume) }
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: projected.path), target)
        try detach()
        try attach(first)
        let available = try await library.entries()
        XCTAssertEqual(available.map(\.id), [link.id])
        XCTAssertNil(available.first?.problem)
        let restored = try await library.collection(pair.id, action: .sync)
        XCTAssertEqual(restored.owned, pair.owned)
        XCTAssertEqual(try Data(contentsOf: projected), Data([2]))
        try detach()
    }
}
