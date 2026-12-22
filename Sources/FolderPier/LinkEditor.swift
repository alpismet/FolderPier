import SwiftUI
import PierCore

struct LinkEditor: View {
    let model: LibraryModel
    let initialSource: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var moving: Bool
    @State private var source: FolderAnchor?
    @State private var parent: FolderAnchor?
    @State private var name = ""
    @State private var problem: LinkProblem?
    @State private var selecting = false
    @State private var task: Task<Void, Never>?
    @State private var plan: Transfer?
    @State private var review: Transfer?
    @State private var mountProblem: LinkProblem? = .extensionRequired
    private var enabled: Bool { mountProblem == nil }
    @State private var acknowledged = false
    private var busy: Bool { selecting || task != nil || model.saving }

    init(model: LibraryModel, initialSource: URL?, moving: Bool) {
        self.model = model
        self.initialSource = initialSource
        _moving = State(initialValue: moving)
    }

    var body: some View {
        if let review {
            ToolSheet(model: model, tool: .review(review), initialIssue: problem)
        } else {
            editor.task {
                mountProblem = await FolderMount.status().problem
                if let initialSource { await select(initialSource, isSource: true) }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(tr("add.title"), systemImage: "folder.badge.plus").font(.title2.weight(.semibold))
            if let plan {
                Text(plan.name).font(.headline)
                Text(plan.source.path + "\n→ " + plan.output.path).textSelection(.enabled)
                Text(plan.count.formatted() + " " + tr("tool.items") + "  ·  " +
                     plan.bytes.formatted(.byteCount(style: .file))).font(.headline)
                Text(tr("tool.verify")).fixedSize(horizontal: false, vertical: true)
            } else {
                Picker(tr("add.title"), selection: $moving) {
                    Text(tr("add.show")).tag(false)
                    Text(tr("add.store")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().disabled(busy)
                    .onChange(of: moving) { parent = nil; problem = nil; acknowledged = false }
                Text(tr(moving ? "tool.moveInfo" : "add.detail"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                picker(tr(moving ? "add.moveSource" : "add.source"), anchor: source,
                       icon: moving ? "folder" : "externaldrive", isSource: true)
                picker(tr(moving ? "add.storeParent" : "add.parent"), anchor: parent,
                       icon: moving ? "externaldrive" : "folder", isSource: false)
                if !moving {
                    TextField(tr("add.name"), text: $name)
                        .textFieldStyle(.roundedBorder).controlSize(.large).disabled(busy)
                        .onChange(of: name) { problem = nil }
                }
                if let source, let parent, !name.isEmpty {
                    let path = parent.url.appendingPathComponent(moving ? source.url.lastPathComponent : name).path
                    Label(path, systemImage: moving ? "externaldrive" : "folder")
                        .lineLimit(2).truncationMode(.middle).help(path).textSelection(.enabled)
                }
            }
            if let mountProblem {
                VStack(alignment: .leading, spacing: 7) {
                    Label(mountProblem.message, systemImage: "info.circle")
                        .fixedSize(horizontal: false, vertical: true)
                    Toggle(tr("add.prepareOnly"), isOn: $acknowledged)
                        .fixedSize(horizontal: false, vertical: true).disabled(busy)
                }
                .font(.callout).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
            }
            if let problem {
                Label(problem.message, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(.orange)
            }
            HStack {
                if busy { ProgressView().controlSize(.small); Text(tr("tool.working")) }
                if plan != nil && !busy {
                    Button(tr("tool.back")) { plan = nil; problem = nil }
                }
                Spacer()
                Button(tr("action.cancel")) {
                    if let task { task.cancel() } else { dismiss() }
                }.keyboardShortcut(.cancelAction).disabled(selecting)
                Button(tr(moving ? (plan == nil ? "tool.preview" : "tool.confirm") :
                            (enabled ? "add.create" : "add.prepare"))) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || source == nil || parent == nil || (!moving && name.isEmpty)
                              || (!enabled && !acknowledged && (!moving || plan != nil)))
            }
        }.padding(24).frame(width: 560).interactiveDismissDisabled(busy)
    }

    nonisolated private static func folder(at url: URL) throws -> FolderAnchor {
        guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
        else { throw LinkProblem.unsafeTree }
        return try FolderAnchor(folder: url)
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
                    panel.resolvesAliases = false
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
            let anchor = try await Task.detached { try Self.folder(at: url) }.value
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

    private func submit() {
        guard let source, let parent, !busy else { return }
        problem = nil
        task = Task {
            defer { task = nil }
            do {
                if moving {
                    let preview = plan == nil
                    let job = try await model.library.move(source.url, to: parent.url, preview: preview,
                                                           expecting: plan?.planID())
                    if preview { plan = job; return }
                    review = job
                } else {
                    let link = try FolderLink(source: source, parent: parent, name: name)
                    _ = try await model.library.show(link, connect: enabled)
                }
                model.filter = .all
                model.search = ""
                await model.reload()
                if !moving { dismiss() }
            } catch {
                problem = error as? LinkProblem ?? (error is CancellationError ? .cancelled : .inaccessible)
                await model.reload()
                if moving { review = model.transfer; plan = nil }
                mountProblem = await FolderMount.status().problem
            }
        }
    }
}
