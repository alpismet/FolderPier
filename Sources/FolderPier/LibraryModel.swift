import AppKit
import Observation
import PierCore

enum LibraryFilter: Hashable {
    case all, available, offline, attention, drive(String)

    func matches(_ problem: LinkProblem?, source: FolderAnchor) -> Bool {
        switch self {
        case .all: true
        case .available: problem == nil
        case .offline: problem == .offline
        case .attention: problem != nil && problem != .offline
        case .drive(let id): source.volumeID == id
        }
    }

    var symbol: String {
        switch self {
        case .all: "folder"
        case .available: "checkmark.circle"
        case .offline: "externaldrive.badge.xmark"
        case .attention: "exclamationmark.triangle"
        case .drive: "externaldrive"
        }
    }
}

struct LinkRequest: Identifiable {
    let id = UUID()
    let source: URL?
}

enum Tool: Identifiable {
    case image
    case move, collect, bringBack(FolderLink), index(FolderLink), review(Transfer)

    var id: String {
        switch self {
        case .image: "image.add"
        case .move: "tool.move"
        case .collect: "tool.collect"
        case .bringBack: "tool.return"
        case .index: "tool.index"
        case .review: "tool.review"
        }
    }
}

@MainActor @Observable
final class LibraryModel {
    let library = LinkLibrary()
    private(set) var collections: [CollectionPair] = []
    private(set) var images: [ImageEntry] = []
    private(set) var collectionProblems: [String: LinkProblem] = [:]
    private(set) var transfer: Transfer?
    private var events: CollectionEvents?
    private var watching: [String] = []
    private var synchronizing = false
    private var needsSync = false
    var tool: Tool?
    var canCreate: Bool {
        tool == nil && request == nil && !saving && !readFailed && transfer == nil
    }

    private(set) var entries: [Entry] = []
    private(set) var loading = true
    private(set) var saving = false
    private var revision = 0
    var readFailed = false
    var problem: LinkProblem?
    var filter: LibraryFilter? = .all
    var search = ""
    var request: LinkRequest?
    var forgetting: FolderLink?

    init() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.ismetalp.FolderPier.changed"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        let volumeEvents = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                      NSWorkspace.didRenameVolumeNotification, NSWorkspace.didWakeNotification] {
            volumeEvents.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.events = nil
                    self?.watching = []
                    self?.refresh()
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        refresh()
    }

    func count(for category: LibraryFilter) -> Int {
        let links = entries.filter { category.matches($0.problem, source: $0.link.source) }
        let groups = collections.filter {
            category.matches(collectionProblems[$0.id.uuidString], source: $0.source)
        }
        let volumes = images.filter { category.matches($0.problem, source: $0.folder.imageDirectory) }
        return links.count + groups.count + volumes.count
    }

    var filtered: [Entry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            let link = entry.link
            return (filter ?? .all).matches(entry.problem, source: link.source) && (query.isEmpty ||
                [link.url.path, link.source.path, link.source.volumeName].contains {
                    $0.localizedStandardContains(query)
                })
        }
    }

    var filteredCollections: [CollectionPair] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return collections.filter { pair in
            let issue = collectionProblems[pair.id.uuidString]
            return (filter ?? .all).matches(issue, source: pair.source) && (query.isEmpty ||
                [pair.parent.path, pair.source.path, pair.source.volumeName].contains {
                    $0.localizedStandardContains(query)
                })
        }
    }

    var filteredImages: [ImageEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return images.filter { item in
            let f = item.folder
            return (filter ?? .all).matches(item.problem, source: f.imageDirectory) && (query.isEmpty ||
                [f.url.path, f.image.path, f.imageDirectory.volumeName].contains { $0.localizedStandardContains(query) })
        }
    }

    var drives: [FolderAnchor] {
        var seen = Set<String>()
        let sources = entries.map(\.link.source) + collections.map(\.source) + images.map(\.folder.imageDirectory)
        return sources.filter { seen.insert($0.volumeID).inserted }
            .sorted { $0.volumeName.localizedStandardCompare($1.volumeName) == .orderedAscending }
    }

    func refresh() {
        Task {
            await reload()
            syncCollections()
        }
    }

    private func watchCollections() {
        let paths = collections.filter { pair in
            let issue = collectionProblems[pair.id.uuidString]
            return pair.enabled && (issue == nil || issue == .conflict)
        }.map(\.source.path).sorted()
        guard paths != watching else { return }
        events = nil
        watching = []
        if paths.isEmpty { return }
        do {
            events = try CollectionEvents(paths: paths) { [weak self] in
                Task { @MainActor in self?.syncCollections() }
            }
            watching = paths
        } catch { problem = .inaccessible }
    }

    private func syncCollections() {
        guard !readFailed, transfer == nil, !collections.isEmpty else { return }
        if synchronizing { needsSync = true; return }
        synchronizing = true
        Task {
            defer { synchronizing = false }
            repeat {
                needsSync = false
                for pair in collections where pair.enabled {
                    do { _ = try await library.collection(pair.id, action: .automatic) }
                    catch LinkProblem.offline, LinkProblem.moved, LinkProblem.differentVolume,
                          LinkProblem.busy, LinkProblem.recovery, LinkProblem.notFound { continue }
                    catch { problem = error as? LinkProblem ?? .inaccessible }
                }
                await reload()
            } while needsSync && !readFailed && transfer == nil
        }
    }

    func reload() async {
        revision += 1
        let expected = revision
        do {
            let result = try await library.snapshot()
            guard expected == revision else { return }
            entries = result.entries.sorted { $0.link.name.localizedStandardCompare($1.link.name) == .orderedAscending }
            collections = result.collections
            images = result.images
            collectionProblems = result.collectionProblems
            transfer = result.transfer
            watchCollections()
            if case .drive(let id) = filter, !drives.contains(where: { $0.volumeID == id }) {
                filter = .all
            }
            readFailed = false
            _ = try? await library.publishFinderStatus()
        } catch {
            guard expected == revision else { return }
            readFailed = true
        }
        loading = false
    }

    func add(_ link: FolderLink) async throws {
        guard !saving else { throw LinkProblem.busy }
        saving = true
        defer { saving = false }
        try await library.add(link)
        filter = .all
        search = ""
        await reload()
        request = nil
    }

    func repair(_ link: FolderLink) {
        change { try await self.library.repair(link.id) }
    }

    func forget(_ link: FolderLink) {
        change { try await self.library.forget(link.id) }
    }

    func update(_ pair: CollectionPair, _ action: CollectionAction) {
        change { _ = try await self.library.collection(pair.id, action: action) }
    }

    func updateImage(_ item: ImageFolder, _ action: ImageAction) {
        change { _ = try await self.library.image(item.id, action: action) }
    }

    func openReference(_ url: URL) {
        Task {
            do {
                let (folder, bytes, sourceAvailable) = try await library.reference(at: url)
                let alert = NSAlert()
                alert.messageText = tr("image.offline")
                let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                alert.informativeText = [url.deletingPathExtension().lastPathComponent + " · " + size,
                    tr(sourceAvailable ? "image.insert" : "image.missing") + " “" + folder.imageDirectory.volumeName + "”",
                    folder.image.path].joined(separator: "\n\n")
                if sourceAvailable { alert.addButton(withTitle: tr("image.connect")) }
                alert.addButton(withTitle: tr("tool.close"))
                NSApp.activate()
                if alert.runModal() == .alertFirstButtonReturn && sourceAvailable { updateImage(folder, .connect) }
            } catch { problem = error as? LinkProblem ?? .inaccessible }
        }
    }

    func finderSetup() {
        Task {
            do {
                let directory = try await library.publishFinderStatus(create: true)
                NSWorkspace.shared.activateFileViewerSelecting([directory])
            } catch { problem = error as? LinkProblem ?? .storage }
        }
    }

    private func change(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do { try await operation() }
            catch { problem = error as? LinkProblem ?? .inaccessible }
            await reload()
        }
    }

    func open(_ link: FolderLink) {
        Task {
            let checked = await Task.detached { Entry(link) }.value
            if let error = checked.problem {
                problem = error
                refresh()
            } else if !NSWorkspace.shared.open(link.source.url) {
                problem = .inaccessible
            }
        }
    }
}

extension LinkProblem {
    var message: String { tr("problem." + rawValue) }
}

extension Entry {
    var status: String { tr("status." + (problem?.rawValue ?? "available")) }
}
