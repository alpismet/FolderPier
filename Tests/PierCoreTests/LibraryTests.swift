import Foundation
import XCTest
@testable import PierCore

@MainActor
final class LibraryTests: XCTestCase {
    private let files = FileManager.default

    private struct Workspace {
        let root: URL
        var library: URL { root.appendingPathComponent("Library") }
        var disk: URL { root.appendingPathComponent("Studio 🎬") }
        var project: URL { root.appendingPathComponent("Projects") }

        func proposal(_ name: String = "Görüntüler") throws -> FolderLink {
            try FolderLink(source: FolderAnchor(folder: disk), parent: FolderAnchor(folder: project), name: name)
        }
    }

    private func isolated(_ test: (Workspace, LinkLibrary) async throws -> Void) async throws {
        let workspace = Workspace(root: files.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        try files.createDirectory(at: workspace.root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: workspace.root) }
        try files.createDirectory(at: workspace.disk, withIntermediateDirectories: false)
        try files.createDirectory(at: workspace.project, withIntermediateDirectories: false)
        try await test(workspace, LinkLibrary(folder: workspace.library))
    }

    func testNewChildWritesToSourceAndSurvivesRelaunch() async throws {
        try await isolated { workspace, library in
            let link = try workspace.proposal()
            try await library.add(link)
            let data = Data("Film".utf8)
            try data.write(to: link.url.appendingPathComponent("new.mov"))
            XCTAssertEqual(try Data(contentsOf: workspace.disk.appendingPathComponent("new.mov")), data)
            let reloaded = try await LinkLibrary(folder: workspace.library).entries()
            XCTAssertEqual(reloaded.count, 1)
            XCTAssertEqual(reloaded.first?.id, link.id)
            XCTAssertNil(reloaded.first?.problem)
            try await library.forget(link.id, removePresentation: false)
            let empty = try await library.entries()
            XCTAssertTrue(empty.isEmpty)
            XCTAssertNoThrow(try link.inspect())
            try await library.add(link)
            let tracked = try await library.entries()
            XCTAssertEqual(tracked.map(\.id), [link.id])
        }
    }

    func testExistingItemsAreNeverReplaced() async throws {
        try await isolated { workspace, library in
            let file = try workspace.proposal("document")
            let folder = try workspace.proposal("folder")
            let foreign = try workspace.proposal("foreign")
            try Data([42]).write(to: file.url)
            try files.createDirectory(at: folder.url, withIntermediateDirectories: false)
            try files.createSymbolicLink(atPath: foreign.url.path, withDestinationPath: "gone")
            for link in [file, folder, foreign] {
                do {
                    try await library.add(link)
                    XCTFail("Should reject a collision")
                } catch { XCTAssertEqual(error as? LinkProblem, .conflict) }
            }
            XCTAssertEqual(try Data(contentsOf: file.url), Data([42]))
            XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: foreign.url.path), "gone")
            let remaining = try await library.entries()
            XCTAssertTrue(remaining.isEmpty)
        }
    }

    func testMissingTargetIsPreservedAndReplacementDetected() async throws {
        try await isolated { workspace, library in
            let link = try workspace.proposal()
            try await library.add(link)
            let away = workspace.root.appendingPathComponent("Away")
            try files.moveItem(at: workspace.disk, to: away)
            XCTAssertEqual(Entry(link).problem, .moved)
            try files.createDirectory(at: workspace.disk, withIntermediateDirectories: false)
            XCTAssertEqual(Entry(link).problem, .moved)
            XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: link.url.path), link.source.path)
            try files.removeItem(at: workspace.disk)
            try files.moveItem(at: away, to: workspace.disk)
            XCTAssertNil(Entry(link).problem)
        }
    }

    func testRepairOnlyRecreatesMissingEntry() async throws {
        try await isolated { workspace, library in
            let link = try workspace.proposal()
            try await library.add(link)
            try files.removeItem(at: link.url)
            XCTAssertEqual(Entry(link).problem, .missingLink)
            try await library.repair(link.id)
            XCTAssertNil(Entry(link).problem)
            try files.removeItem(at: link.url)
            try Data([7]).write(to: link.url)
            do {
                try await library.repair(link.id)
                XCTFail("Should keep the new file")
            } catch { XCTAssertEqual(error as? LinkProblem, .conflict) }
            XCTAssertEqual(try Data(contentsOf: link.url), Data([7]))
        }
    }

    func testRejectsCyclesAndInvalidNames() async throws {
        try await isolated { workspace, _ in
            for name in ["", ".", "..", "a/b", "one:two", "x\u{0}y", " a", String(repeating: "a", count: 256)] {
                XCTAssertThrowsError(try workspace.proposal(name))
            }
            let source = try FolderAnchor(folder: workspace.root)
            let parent = try FolderAnchor(folder: workspace.project)
            XCTAssertThrowsError(try FolderLink(source: source, parent: parent, name: "loop"))
            XCTAssertThrowsError(try FolderLink(source: parent, parent: parent, name: "loop"))
        }
    }

    func testDamagedCatalogAndReplacedParentBlockWrites() async throws {
        try await isolated { workspace, library in
            let link = try workspace.proposal()
            try files.moveItem(at: workspace.project, to: workspace.root.appendingPathComponent("old"))
            try files.createDirectory(at: workspace.project, withIntermediateDirectories: false)
            do {
                try await library.add(link)
                XCTFail("Parent identity changed")
            } catch { XCTAssertEqual(error as? LinkProblem, .moved) }
            let catalog = workspace.library.appendingPathComponent("links.json")
            try Data([1]).write(to: catalog)
            do {
                try await library.add(try workspace.proposal())
                XCTFail("Must preserve unreadable catalog")
            } catch { XCTAssertEqual(error as? LinkProblem, .storage) }
            XCTAssertEqual(try Data(contentsOf: catalog), Data([1]))
            XCTAssertTrue(try files.contentsOfDirectory(atPath: workspace.project.path).isEmpty)
        }
    }

    func testLibraryRejectsIndirectCycleAndDuplicate() async throws {
        try await isolated { workspace, library in
            let link = try workspace.proposal()
            try await library.add(link)
            do {
                try await library.add(link)
                XCTFail("Should reject a duplicate")
            } catch { XCTAssertEqual(error as? LinkProblem, .alreadyListed) }
            let reverse = try FolderLink(source: link.parent, parent: link.source, name: "back")
            do {
                try await library.add(reverse)
                XCTFail("Should reject an indirect cycle")
            } catch { XCTAssertEqual(error as? LinkProblem, .recursiveLink) }
            XCTAssertTrue(try files.contentsOfDirectory(atPath: workspace.disk.path).isEmpty)
        }
    }

    func testOfflineAndWrongDevicePreserveLink() async throws {
        try await isolated { workspace, library in
            let link = try workspace.proposal()
            try await library.add(link)
            let json = try JSONEncoder().encode(link)
            var data = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
            var anchor = try XCTUnwrap(data["source"] as? [String: Any])
            for (key, value, expected) in [
                ("mountPath", workspace.root.appendingPathComponent("unmounted").path, LinkProblem.offline),
                ("volumeID", UUID().uuidString, LinkProblem.differentVolume)
            ] {
                let original = anchor[key]
                anchor[key] = value
                data["source"] = anchor
                let altered = try JSONDecoder().decode(FolderLink.self, from: JSONSerialization.data(withJSONObject: data))
                XCTAssertEqual(Entry(altered).problem, expected)
                XCTAssertThrowsError(try altered.create())
                anchor[key] = original
            }
            XCTAssertNil(Entry(link).problem)
        }
    }

    func testExternalVolumeWrites() async throws {
        guard let path = ProcessInfo.processInfo.environment["FOLDERPIER_TEST_VOLUME"] else {
            throw XCTSkip("Set FOLDERPIER_TEST_VOLUME to test on a second local volume")
        }
        try await isolated { workspace, library in
            let mount = URL(fileURLWithPath: path, isDirectory: true)
            let external = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                         appropriateFor: mount, create: true)
            defer { try? files.removeItem(at: external) }
            let source = try FolderAnchor(folder: external)
            let parent = try FolderAnchor(folder: workspace.project)
            XCTAssertNotEqual(source.volumeID, parent.volumeID)
            XCTAssertEqual(source.volumeID, try FolderAnchor(folder: mount).volumeID)
            let link = try FolderLink(source: source, parent: parent, name: "Footage")
            try await library.add(link)
            let bytes = Data("External media".utf8)
            try bytes.write(to: link.url.appendingPathComponent("take.mov"))
            XCTAssertEqual(try Data(contentsOf: external.appendingPathComponent("take.mov")), bytes)
            XCTAssertNil(Entry(link).problem)
        }
    }
}
