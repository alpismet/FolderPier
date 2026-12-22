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

    func testFinderFolderWithOfflineCatalog() async throws {
        guard ProcessInfo.processInfo.environment["FOLDERPIER_TEST_IMAGES"] == "1" else {
            throw XCTSkip("Set FOLDERPIER_TEST_IMAGES=1 to run the disk image test")
        }
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let project = root.appendingPathComponent("Stüdyo - Finder".decomposedStringWithCanonicalMapping)
        try files.createDirectory(at: project, withIntermediateDirectories: true)
        let image = root.appendingPathComponent("Studio.sparseimage")
        let fixture = root.appendingPathComponent("Fixture")
        let library = LinkLibrary(folder: root.appendingPathComponent("Library"))
        try diskImage(["create", "-size", "64m", "-fs", "APFS", "-type", "SPARSE",
                       "-volname", "ImageFixture", image.path])
        try diskImage(["attach", "-nobrowse", "-mountpoint", fixture.path, image.path])
        let expected = Data("existing file".utf8)
        let child = fixture.appendingPathComponent("Interviews")
        try files.createDirectory(at: child, withIntermediateDirectories: false)
        try expected.write(to: child.appendingPathComponent("café.txt"))
        try diskImage(["detach", fixture.path])
        let request = try ImageFolder(image: image, parent: project, name: "2")
        let target = request.url
        let original = try FolderAnchor(folder: project)
        defer {
            if let mounted = try? ImageDisk.verify(image, at: target) {
                try? ImageDisk.detach(image, at: target, id: mounted.volumeID)
            }
            if let local = try? FolderAnchor(folder: target), local.volumeID == original.volumeID {
                try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: target.path)
                try? files.setAttributes([.posixPermissions: 0o700],
                                         ofItemAtPath: target.appendingPathComponent("Interviews").path)
                try? files.removeItem(at: root)
            }
        }
        _ = try await library.addImage(request, preview: true)
        XCTAssertFalse(files.fileExists(atPath: target.path))
        let registered: ImageFolder
        do { registered = try await library.addImage(request) }
        catch { XCTFail("Registration failed: \(error)"); return }
        let file = target.appendingPathComponent("Interviews/café.txt")
        let marker = file.appendingPathExtension(ImageReference.suffix)
        XCTAssertFalse(files.fileExists(atPath: file.path))
        let resolved = try await library.reference(at: marker)
        XCTAssertEqual(resolved.folder.id, registered.id)
        XCTAssertEqual(resolved.bytes, expected.count)
        XCTAssertTrue(resolved.sourceAvailable)
        let away = root.appendingPathComponent("Away.sparseimage")
        try files.moveItem(at: image, to: away)
        let missing = try await library.reference(at: marker)
        XCTAssertFalse(missing.sourceAvailable)
        try files.moveItem(at: away, to: image)
        XCTAssertFalse(files.isWritableFile(atPath: target.path))
        XCTAssertEqual(try ImageReference.read(marker).bytes, expected.count)
        _ = try await library.image(registered.id, action: .showDrive)
        let tags = try target.resourceValues(forKeys: [.tagNamesKey]).tagNames
        XCTAssertTrue(tags?.contains("FolderPier · " + registered.imageDirectory.volumeName) == true)
        _ = try await library.image(registered.id, action: .connect, preview: true)
        XCTAssertTrue(files.fileExists(atPath: marker.path))
        do { _ = try await library.image(registered.id, action: .connect) }
        catch { XCTFail("First connection failed: \(error)"); return }
        XCTAssertThrowsError(try ImageDisk.requireDetached(image)) {
            XCTAssertEqual($0 as? LinkProblem, .busy)
        }
        let snapshot = try await library.snapshot()
        XCTAssertNil(snapshot.images.first?.problem)
        XCTAssertFalse(files.fileExists(atPath: marker.path))
        XCTAssertEqual(try Data(contentsOf: file), expected)
        XCTAssertNotEqual(try FolderAnchor(folder: target).volumeID, original.volumeID)
        XCTAssertFalse(try file.resourceValues(forKeys: [.tagNamesKey]).tagNames?.isEmpty == false)
        try expected.write(to: target.appendingPathComponent("added.txt"))
        let beforeInterruption = try await library.snapshot().images[0]
        XCTAssertNil(beforeInterruption.problem)
        var interrupted = beforeInterruption.folder
        let beforeAnchor = try FolderAnchor(folder: target)
        XCTAssertEqual(beforeAnchor.volumeID, interrupted.volumeID)
        XCTAssertEqual(URL(fileURLWithPath: beforeAnchor.mountPath).standardizedFileURL.path, target.path)
        var checkpoint: ImageFolder?
        do { try interrupted.disconnect(preview: false) { checkpoint = $0 } }
        catch { XCTFail("First disconnect failed: \(error)"); return }
        var recovered = try XCTUnwrap(checkpoint)
        recovered.reconcileCatalog()
        XCTAssertEqual(recovered, interrupted)
        // Simulate reopening the library after an interrupted final save.
        var prior = try await library.read()
        prior.images = [try XCTUnwrap(checkpoint)]
        try await library.save(prior)
        let recoveredSnapshot = try await library.snapshot()
        XCTAssertEqual(recoveredSnapshot.images.first?.folder, interrupted)
        XCTAssertEqual(recoveredSnapshot.images.first?.problem, .offline)
        do {
            _ = try await library.image(registered.id, action: .connect)
        } catch {
            XCTFail("Second connection failed: \(error)")
            return
        }
        let secondMount = try await library.snapshot()
        XCTAssertNil(secondMount.images.first?.problem)
        XCTAssertEqual(secondMount.images.first?.folder, interrupted)
        do { _ = try await library.image(registered.id, action: .disconnect) }
        catch { XCTFail("Second disconnect failed: \(error)"); return }
        let fresh = try await library.snapshot()
        XCTAssertEqual(fresh.images.first?.problem, .offline)
        XCTAssertTrue(files.fileExists(atPath: target.appendingPathComponent("added.txt.folderpieritem").path))
        let hidden = try files.contentsOfDirectory(atPath: project.path)
        XCTAssertFalse(hidden.contains { $0.hasPrefix(".folderpier-catalog-") })
        _ = try await library.image(registered.id, action: .hideDrive)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
        let extra = target.appendingPathComponent("Empty")
        try files.createDirectory(at: extra, withIntermediateDirectories: false)
        do {
            _ = try await library.image(registered.id, action: .connect)
            XCTFail("Must never hide an unrecognized empty directory")
        } catch { XCTAssertEqual(error as? LinkProblem, .conflict) }
        try files.removeItem(at: extra)
        let forged = target.appendingPathComponent("renamed.folderpieritem")
        try files.copyItem(at: marker, to: forged)
        do {
            _ = try await library.reference(at: forged)
            XCTFail("A copied marker must not initiate a connection")
        } catch { XCTAssertEqual(error as? LinkProblem, .notFound) }
        try files.removeItem(at: forged)
        let unowned = target.appendingPathComponent("local.txt")
        try expected.write(to: unowned)
        do {
            _ = try await library.image(registered.id, action: .connect)
            XCTFail("Must never hide local content")
        } catch { XCTAssertEqual(error as? LinkProblem, .conflict) }
        XCTAssertEqual(try Data(contentsOf: unowned), expected)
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
