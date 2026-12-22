import Foundation
import XCTest
@testable import PierCore

@MainActor
final class AdvancedTests: XCTestCase {
    let files = FileManager.default

    struct Fixture {
        let root: URL
        let source: URL
        let destination: URL
        let store: URL
        let library: LinkLibrary
        var item: URL { source.appendingPathComponent("café.txt") }

        func createLink() async throws -> FolderLink {
            let link = try FolderLink(source: FolderAnchor(folder: source),
                                      parent: FolderAnchor(folder: destination), name: "Footage")
            try await library.add(link)
            return link
        }
    }

    private func isolated(_ test: (Fixture) async throws -> Void) async throws {
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = root.appendingPathComponent("Library")
        let fixture = Fixture(root: root, source: root.appendingPathComponent("Studio"),
                              destination: root.appendingPathComponent("Media"),
                              store: store, library: LinkLibrary(folder: store))
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        for directory in [store, fixture.source, fixture.destination] {
            try files.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        try Data("🎬".utf8).write(to: fixture.item)
        try await test(fixture)
    }

    func testMoveReviewAndReturn() async throws {
        try await isolated { f in
            let preview = try await f.library.move(f.source, to: f.destination, preview: true)
            XCTAssertFalse(files.fileExists(atPath: preview.output.path))
            let job = try await f.library.move(f.source, to: f.destination)
            XCTAssertTrue(try f.source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
            XCTAssertEqual(try Data(contentsOf: job.backup.appendingPathComponent("café.txt")), Data("🎬".utf8))
            let reopened = LinkLibrary(folder: f.store)
            let snapshot = try await reopened.snapshot()
            XCTAssertEqual(snapshot.transfer?.phase, .review)
            try await reopened.resolve(job.id, action: .keep)
            let returned = try await reopened.bringBack(job.id)
            try await reopened.resolve(returned.id, action: .keep)
            let result = try await reopened.snapshot()
            XCTAssertTrue(result.entries.isEmpty)
            XCTAssertEqual(try Data(contentsOf: f.item), Data("🎬".utf8))
            XCTAssertTrue(files.fileExists(atPath: job.output.path))
        }
    }

    func testPreviewCannotApproveEditedSourceOrSymlink() async throws {
        try await isolated { f in
            let plan = try await f.library.move(f.source, to: f.destination, preview: true)
            try Data([2]).write(to: f.item)
            do {
                _ = try await f.library.move(f.source, to: f.destination, expecting: plan.planID())
                XCTFail("Stale approval")
            } catch { XCTAssertEqual(error as? LinkProblem, .changed) }
            let alias = f.root.appendingPathComponent("alias", isDirectory: true)
            try files.createSymbolicLink(at: alias, withDestinationURL: f.source)
            do {
                _ = try await f.library.move(alias, to: f.destination, preview: true)
                XCTFail("Moving a symlink would move its real target")
            } catch { XCTAssertEqual(error as? LinkProblem, .unsafeTree) }
            let snapshot = try await f.library.snapshot()
            XCTAssertNil(snapshot.transfer)
            XCTAssertFalse(files.fileExists(atPath: plan.output.path))
        }
    }

    func testExternalRoundTripWithMetadata() async throws {
        guard let path = ProcessInfo.processInfo.environment["FOLDERPIER_TEST_VOLUME"] else {
            throw XCTSkip("Set FOLDERPIER_TEST_VOLUME to a second writable APFS volume")
        }
        try await isolated { f in
            let mount = URL(fileURLWithPath: path, isDirectory: true)
            let external = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                         appropriateFor: mount, create: true)
            defer { try? files.removeItem(at: external) }
            XCTAssertNotEqual(try FolderAnchor(folder: f.source).volumeID,
                              try FolderAnchor(folder: external).volumeID)
            let name = "org.folderpier.fixture"
            XCTAssertEqual(setxattr(f.item.path, name, "clip", 4, 0, 0), 0)
            let original = try TreeManifest.scan(f.source)
            let preview = try await f.library.move(f.source, to: external, preview: true)
            let job = try await f.library.move(f.source, to: external, expecting: preview.planID())
            XCTAssertEqual(try TreeManifest.scan(job.output), original)
            try await f.library.resolve(job.id, action: .keep)
            let back = try await f.library.bringBack(job.id)
            try await f.library.resolve(back.id, action: .keep)
            XCTAssertEqual(try TreeManifest.scan(f.source), original)
            XCTAssertEqual(getxattr(f.item.path, name, nil, 0, 0, 0), 4)
        }
    }

    func testUndoReturnRestoresManagedLink() async throws {
        try await isolated { f in
            let link = try await f.createLink()
            let job = try await f.library.bringBack(link.id)
            try await f.library.resolve(job.id, action: .undo)
            let snapshot = try await f.library.snapshot()
            XCTAssertEqual(snapshot.entries, [Entry(link)])
            XCTAssertNil(snapshot.entries.first?.problem)
            XCTAssertNil(snapshot.transfer)
            XCTAssertEqual(try Data(contentsOf: f.item), Data("🎬".utf8))
        }
    }

    func testPreparedCollisionOnRestartPreservesBothTrees() async throws {
        try await isolated { f in
            let manifest = try TreeManifest.scan(f.source)
            var job = try await f.library.move(f.source, to: f.destination, preview: true)
            try job.prepare(manifest)
            try await f.library.save(LibraryState(transfer: job))
            try files.createDirectory(at: job.output, withIntermediateDirectories: false)
            let foreign = job.output.appendingPathComponent("keep")
            try Data([7]).write(to: foreign)
            let restarted = LinkLibrary(folder: f.store)
            do {
                try await restarted.resolve(job.id, action: .resume)
                XCTFail("An existing destination must win")
            } catch { XCTAssertEqual(error as? LinkProblem, .conflict) }
            try await restarted.resolve(job.id, action: .abandon)
            XCTAssertEqual(try TreeManifest.scan(f.source), manifest)
            XCTAssertEqual(try TreeManifest.scan(job.stage), manifest)
            XCTAssertEqual(try Data(contentsOf: foreign), Data([7]))
        }
    }

    func testFinderExportIsOptInAndExcludesCatalog() async throws {
        try await isolated { f in
            let link = try await f.createLink()
            _ = try await f.library.capture(link.id)
            let directory = try await f.library.publishFinderStatus()
            XCTAssertFalse(files.fileExists(atPath: directory.path))
            try await f.library.publishFinderStatus(create: true)
            let file = directory.appendingPathComponent("folderpier-status.json")
            let rows = try JSONDecoder().decode([[String: String]].self, from: Data(contentsOf: file))
            XCTAssertEqual(rows, [["state": "available", "original": link.source.path, "path": link.url.path]])
            try files.moveItem(at: f.source, to: f.root.appendingPathComponent("Elsewhere"))
            try await f.library.publishFinderStatus()
            let changed = try JSONDecoder().decode([[String: String]].self, from: Data(contentsOf: file))
            XCTAssertEqual(changed.first?["state"], "moved")
        }
    }

    func testRestartImmediatelyAfterSwap() async throws {
        try await isolated { f in
            let src = try FolderAnchor(folder: f.source)
            let dst = try FolderAnchor(folder: f.destination)
            let manifest = try TreeManifest.scan(f.source)
            var job = try Transfer(source: src, destination: dst, original: nil, manifest: manifest,
                                   available: Int64.max)
            try job.prepare(manifest)
            var state = LibraryState(transfer: job)
            try await f.library.save(state)
            try job.commit(into: &state)
            // Simulate process loss before the post-swap journal write.
            let restarted = LinkLibrary(folder: f.store)
            try await restarted.resolve(job.id, action: .resume)
            let recovered = try await restarted.snapshot()
            XCTAssertEqual(recovered.entries.count, 1)
            try await restarted.resolve(job.id, action: .undo)
            XCTAssertEqual(try Data(contentsOf: f.item), Data("🎬".utf8))
            let final = try await restarted.snapshot()
            XCTAssertNil(final.transfer)
            XCTAssertTrue(final.entries.isEmpty)
        }
    }

    func testEditDuringReviewBlocksUnsafeUndo() async throws {
        try await isolated { f in
            let job = try await f.library.move(f.source, to: f.destination)
            try Data([1]).write(to: f.item)
            do {
                try await f.library.resolve(job.id, action: .undo)
                XCTFail("Unverified copy")
            } catch { XCTAssertEqual(error as? LinkProblem, .changed) }
            try await f.library.resolve(job.id, action: .keep)
            XCTAssertEqual(try Data(contentsOf: f.item), Data([1]))
        }
    }

    func testCapacityAndUnsupportedTree() async throws {
        try await isolated { f in
            let manifest = try TreeManifest.scan(f.source)
            XCTAssertThrowsError(try Transfer(source: FolderAnchor(folder: f.source),
                                              destination: FolderAnchor(folder: f.destination),
                                              original: nil, manifest: manifest, available: 0)) { error in
                XCTAssertEqual(error as? LinkProblem, .noSpace)
            }
            try files.linkItem(at: f.item, to: f.source.appendingPathComponent("other"))
            XCTAssertThrowsError(try TreeManifest.scan(f.source))
        }
    }

    func testInterruptedStageKeepsOriginalAndCanBeReleased() async throws {
        try await isolated { f in
            let job = try await f.library.move(f.source, to: f.destination, preview: true)
            try await f.library.save(LibraryState(transfer: job))
            let reopened = LinkLibrary(folder: f.store)
            try await reopened.resolve(job.id, action: .abandon)
            XCTAssertEqual(try Data(contentsOf: f.item), Data("🎬".utf8))
            XCTAssertFalse(files.fileExists(atPath: job.output.path))
        }
    }

    func testRestartUndoBeforeAndAfterSwap() async throws {
        for swapped in [false, true] {
            try await isolated { f in
                var job = try await f.library.move(f.source, to: f.destination)
                job.beginUndo()
                var state = try await f.library.read()
                state.transfer = job
                try await f.library.save(state)
                if swapped { try job.undo(into: &state) }
                let restarted = LinkLibrary(folder: f.store)
                try await restarted.resolve(job.id, action: .resume)
                let result = try await restarted.snapshot()
                XCTAssertNil(result.transfer)
                XCTAssertTrue(result.entries.isEmpty)
                XCTAssertEqual(try Data(contentsOf: f.item), Data("🎬".utf8))
            }
        }
    }

    func testRestartDisposalAfterBackupLeftProject() async throws {
        try await isolated { f in
            var job = try await f.library.move(f.source, to: f.destination)
            job.beginRecycle()
            var state = try await f.library.read()
            state.transfer = job
            try await f.library.save(state)
            // Simulate a completed Trash move without using the user's Trash.
            let parked = f.root.appendingPathComponent("Parked")
            try files.moveItem(at: job.backup, to: parked)
            let restarted = LinkLibrary(folder: f.store)
            try await restarted.resolve(job.id, action: .resume)
            let result = try await restarted.snapshot()
            XCTAssertNil(result.transfer)
            XCTAssertEqual(result.entries.count, 1)
            XCTAssertEqual(try Data(contentsOf: f.item), Data("🎬".utf8))
            XCTAssertEqual(try Data(contentsOf: parked.appendingPathComponent("café.txt")), Data("🎬".utf8))
        }
    }

    func testCancellationBeforePublishingCopy() async throws {
        try await isolated { f in
            let manifest = try TreeManifest.scan(f.source)
            let job = try await f.library.move(f.source, to: f.destination, preview: true)
            let task = Task {
                var pending = job
                try pending.prepare(manifest)
            }
            task.cancel()
            do {
                try await task.value
                XCTFail("Cancelled before copy")
            } catch is CancellationError {}
            XCTAssertEqual(try TreeManifest.scan(f.source), manifest)
            XCTAssertFalse(files.fileExists(atPath: job.output.path))
        }
    }

    func testOfflineSearchBudgetAndSymlinkBoundary() async throws {
        try await isolated { f in
            try files.createSymbolicLink(at: f.source.appendingPathComponent("outside"), withDestinationURL: f.root)
            let link = try await f.createLink()
            let index = try await f.library.capture(link.id)
            XCTAssertEqual(index.items.count, 1)
            do {
                _ = try await f.library.capture(link.id, limit: 2)
                XCTFail("Budget should stop capture")
            } catch { XCTAssertEqual(error as? LinkProblem, .budget) }
            try files.moveItem(at: f.source, to: f.root.appendingPathComponent("Elsewhere"))
            let stored = try await f.library.index(link.id)
            XCTAssertEqual(stored?.search("CAFÉ").count, 1)
            try await f.library.clearIndex(link.id)
            let empty = try await f.library.index(link.id)
            XCTAssertNil(empty)
        }
    }

    func testCollectionTracksOnlyItsOwnLinks() async throws {
        try await isolated { f in
            let pair = try CollectionPair(source: FolderAnchor(folder: f.source),
                                          parent: FolderAnchor(folder: f.destination))
            let first = try await f.library.collect(pair)
            XCTAssertEqual(first.owned.count, 1)
            let local = f.destination.appendingPathComponent("café.txt")
            try files.removeItem(at: local)
            try Data([7]).write(to: local)
            try files.removeItem(at: f.item)
            try Data([2]).write(to: f.source.appendingPathComponent("clip"))
            let second = try await f.library.collection(pair.id, action: .sync)
            XCTAssertEqual(second.conflicts.count, 1)
            XCTAssertEqual(try Data(contentsOf: local), Data([7]))
            try files.removeItem(at: f.source.appendingPathComponent("clip"))
            _ = try await f.library.collection(pair.id, action: .sync)
            XCTAssertFalse(try files.contentsOfDirectory(atPath: f.destination.path).contains("clip"))
            try files.moveItem(at: f.source, to: f.root.appendingPathComponent("Offline"))
            do {
                _ = try await f.library.collection(pair.id, action: .sync)
                XCTFail("Offline sources are never empty")
            } catch { XCTAssertEqual(error as? LinkProblem, .moved) }
            XCTAssertEqual(try Data(contentsOf: local), Data([7]))
        }
    }

    func testLegacyCatalogAndCancelledCapture() async throws {
        try await isolated { f in
            let link = try await f.createLink()
            let file = f.store.appendingPathComponent("links.json")
            var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            legacy["version"] = 1
            try JSONSerialization.data(withJSONObject: legacy).write(to: file)
            let capture = Task {
                try Task.checkCancellation()
                return try await f.library.capture(link.id)
            }
            capture.cancel()
            do {
                _ = try await capture.value
                XCTFail("Capture was cancelled")
            } catch is CancellationError {}
            let loaded = try await f.library.snapshot()
            XCTAssertEqual(loaded.entries.first?.id, link.id)
            let index = try await f.library.index(link.id)
            XCTAssertNil(index)
        }
    }
}
