import AppKit
import Observation
import PierCore

enum LibraryFilter: Hashable {
    case all, available, offline, attention, drive(String)

    func matches(_ entry: Entry) -> Bool {
        switch self {
        case .all: true
        case .available: entry.problem == nil
        case .offline: entry.problem == .offline
        case .attention: entry.problem != nil && entry.problem != .offline
        case .drive(let id): entry.link.source.volumeID == id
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

@MainActor @Observable
final class LibraryModel {
    private let library = LinkLibrary(folder: URL.applicationSupportDirectory
        .appending(path: "FolderPier", directoryHint: .isDirectory))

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
        let volumeEvents = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                      NSWorkspace.didRenameVolumeNotification, NSWorkspace.didWakeNotification] {
            volumeEvents.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        refresh()
    }

    var filtered: [Entry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            let link = entry.link
            return (filter ?? .all).matches(entry) && (query.isEmpty ||
                [link.url.path, link.source.path, link.source.volumeName].contains {
                    $0.localizedStandardContains(query)
                })
        }
    }

    var drives: [FolderAnchor] {
        var seen = Set<String>()
        return entries.map(\.link.source).filter { seen.insert($0.volumeID).inserted }
            .sorted { $0.volumeName.localizedStandardCompare($1.volumeName) == .orderedAscending }
    }

    func refresh() {
        Task { await reload() }
    }

    private func reload() async {
        revision += 1
        let expected = revision
        do {
            let result = try await library.entries()
            guard expected == revision else { return }
            entries = result.sorted { $0.link.name.localizedStandardCompare($1.link.name) == .orderedAscending }
            if case .drive(let id) = filter, !drives.contains(where: { $0.volumeID == id }) {
                filter = .all
            }
            readFailed = false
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
