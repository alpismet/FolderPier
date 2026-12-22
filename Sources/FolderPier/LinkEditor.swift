import SwiftUI
import PierCore

struct LinkEditor: View {
    let model: LibraryModel
    let initialSource: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var source: FolderAnchor?
    @State private var parent: FolderAnchor?
    @State private var name = ""
    @State private var problem: LinkProblem?
    @State private var selecting = false

    private var busy: Bool { selecting || model.saving }

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            Label(tr("add.title"), systemImage: "link.badge.plus")
                .font(.title2.weight(.semibold))
            picker(tr("add.source"), anchor: source, icon: "externaldrive", isSource: true)
            picker(tr("add.parent"), anchor: parent, icon: "folder", isSource: false)
            VStack(alignment: .leading, spacing: 7) {
                Text(tr("add.name")).font(.headline)
                TextField(tr("add.nameHint"), text: $name)
                    .textFieldStyle(.roundedBorder).controlSize(.large).onChange(of: name) { problem = nil }
            }
            .disabled(busy)
            VStack(alignment: .leading, spacing: 8) {
                if let parent, !name.isEmpty {
                    Label(parent.url.appendingPathComponent(name).path, systemImage: "link")
                        .textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                }
                Text(tr("add.detail")).foregroundStyle(.secondary)
                if let problem {
                    Label(problem.message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.primary).symbolRenderingMode(.multicolor)
                }
            }
            .font(.callout).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(tr("action.cancel")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                Button(tr("add.create")) { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || source == nil || parent == nil || name.isEmpty)
            }
        }
        .padding(26).frame(width: 520).interactiveDismissDisabled(busy)
        .task {
            if let initialSource { await select(initialSource, isSource: true) }
        }
    }

    private func picker(_ title: String, anchor: FolderAnchor?, icon: String, isSource: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline)
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(.tint)
                Text(anchor?.path ?? tr("add.unselected"))
                    .lineLimit(1).truncationMode(.middle).help(anchor?.path ?? title)
                    .foregroundStyle(anchor == nil ? .secondary : .primary)
                Spacer()
                Button(tr("action.choose")) {
                    let panel = NSOpenPanel()
                    panel.title = title
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.canCreateDirectories = !isSource
                    panel.allowsMultipleSelection = false
                    panel.directoryURL = anchor?.url
                    panel.prompt = tr("action.select")
                    if panel.runModal() == .OK, let url = panel.url {
                        Task { await select(url, isSource: isSource) }
                    }
                }
                .accessibilityLabel(title)
            }
            .padding(10).background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary))
        }
        .disabled(busy)
    }

    private func select(_ url: URL, isSource: Bool) async {
        selecting = true
        defer { selecting = false }
        do {
            let anchor = try await Task.detached { try FolderAnchor(folder: url) }.value
            if isSource {
                if name.isEmpty || name == source?.url.lastPathComponent { name = anchor.url.lastPathComponent }
                source = anchor
            } else {
                parent = anchor
            }
            problem = nil
        } catch {
            if isSource { source = nil } else { parent = nil }
            problem = error as? LinkProblem ?? .inaccessible
        }
    }

    private func create() {
        guard let source, let parent, !busy else { return }
        let proposedName = name
        selecting = true
        Task {
            defer { selecting = false }
            do {
                let link = try await Task.detached {
                    try FolderLink(source: source, parent: parent, name: proposedName)
                }.value
                try await model.add(link)
            } catch {
                problem = error as? LinkProblem ?? .inaccessible
            }
        }
    }
}
