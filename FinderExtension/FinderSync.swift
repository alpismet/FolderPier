import AppKit
import FinderSync

private struct Record: Decodable {
    let path: String
    let original: String
    let state: String

    var badge: String {
        switch state {
        case "available", "offline", "disconnected": return state
        default: return "attention"
        }
    }
}

@objc(FolderPierFinder)
final class FolderPierFinder: FIFinderSync {
    private let controller = FIFinderSyncController.default()
    private var records = [String: Record]()
    private var visible = Set<URL>()
    private let bookmark = "statusDirectory"

    override init() {
        super.init()
        for (id, symbol, label) in [
            ("available", "checkmark.circle.fill", "status.available"),
            ("disconnected", "circle.dotted", "folder.ready"),
            ("offline", "externaldrive.badge.xmark", "status.offline"),
            ("attention", "exclamationmark.triangle.fill", "sidebar.attention")
        ] {
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: text(label)) {
                controller.setBadgeImage(image, label: text(label), forBadgeIdentifier: id)
            }
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(refresh), name: Notification.Name("com.ismetalp.FolderPier.badges"),
            object: nil
        )
        refresh()
    }

    private func text(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "Localizable")
    }

    override var toolbarItemName: String { "FolderPier" }
    override var toolbarItemToolTip: String { text("finder.title") }
    override var toolbarItemImage: NSImage {
        NSImage(systemSymbolName: "folder.badge.gearshape", accessibilityDescription: toolbarItemName)
            ?? NSImage(size: NSSize(width: 16, height: 16))
    }

    private func load() throws -> [Record] {
        guard let data = UserDefaults.standard.data(forKey: bookmark) else { return [] }
        var stale = false
        let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale, url.startAccessingSecurityScopedResource() else { return [] }
        defer { url.stopAccessingSecurityScopedResource() }
        let status = url.appendingPathComponent("folderpier-status.json")
        return try JSONDecoder().decode([Record].self, from: Data(contentsOf: status))
    }

    @objc private func refresh() {
        let rows = (try? load()) ?? []
        records = Dictionary(rows.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        controller.directoryURLs = Set(rows.map {
            URL(fileURLWithPath: $0.path, isDirectory: false).deletingLastPathComponent()
        })
        for url in visible {
            controller.setBadgeIdentifier(records[url.path]?.badge ?? "", for: url)
        }
    }

    override func requestBadgeIdentifier(for url: URL) {
        guard let row = records[url.path] else { return }
        visible.insert(url)
        controller.setBadgeIdentifier(row.badge, for: url)
    }

    override func endObservingDirectory(at url: URL) {
        visible = visible.filter { $0.deletingLastPathComponent().path != url.path }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let menu = NSMenu(title: toolbarItemName)
        if menuKind == .toolbarItemMenu {
            menu.addItem(withTitle: text("finder.choose"), action: #selector(connect), keyEquivalent: "")
            if UserDefaults.standard.data(forKey: bookmark) != nil {
                menu.addItem(withTitle: text("finder.disconnect"), action: #selector(disconnect), keyEquivalent: "")
            }
        } else if let url = controller.selectedItemURLs()?.first, let record = records[url.path] {
            menu.addItem(withTitle: text("finder.copy"), action: #selector(copyPath), keyEquivalent: "")
                .representedObject = record.original
        } else { return nil }
        return menu
    }

    @objc private func connect() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = text("finder.message")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url.appendingPathComponent("folderpier-status.json"))
            _ = try JSONDecoder().decode([Record].self, from: data)
            let saved = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                             includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(saved, forKey: bookmark)
            refresh()
        } catch {
            let alert = NSAlert()
            alert.messageText = text("finder.invalid")
            alert.runModal()
        }
    }

    @objc private func disconnect() {
        UserDefaults.standard.removeObject(forKey: bookmark)
        refresh()
    }

    @objc private func copyPath(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }
}
