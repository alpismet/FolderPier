import SwiftUI
import PierCore

struct ToolSheet: View {
    let model: LibraryModel
    let tool: Tool
    @Environment(\.dismiss) private var dismiss
    @State private var source: URL?
    @State private var destination: URL?
    @State private var plan: Transfer?
    @State private var pair: CollectionPair?
    @State private var task: Task<Void, Never>?
    @State private var issue: LinkProblem?
    @State private var confirmTrash = false
    @State private var index: OfflineIndex?
    @State private var search = ""

    private var running: Bool { task != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(tr(tool.id)).font(.title2.weight(.semibold))
                Spacer()
                if running { ProgressView().controlSize(.small) }
            }
            switch tool {
            case .index(let link): catalog(link)
            case .review(let job): review(job)
            default: setup
            }
            if let issue {
                Label(issue.message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button(tr(running ? "action.cancel" : "tool.close")) {
                    if let task { task.cancel() } else { dismiss() }
                }.keyboardShortcut(.cancelAction)
                Spacer()
                controls.disabled(running)
            }
        }
        .padding(24).frame(width: 560).interactiveDismissDisabled(running)
        .alert(tr("review.recycle"), isPresented: $confirmTrash) {
            Button(tr("action.cancel"), role: .cancel) {}
            Button(tr("review.recycle"), role: .destructive) {
                if case .review(let job) = tool { resolve(job, .recycle) }
            }
        } message: { Text(tr("review.confirm")) }
    }

    @ViewBuilder private var setup: some View {
        if let plan {
            path(tr("tool.source"), plan.source.url)
            path(tr("tool.to"), plan.output)
            HStack {
                Label(plan.count.formatted() + " " + tr("tool.items"), systemImage: "doc.on.doc")
                Spacer()
                Text(plan.bytes.formatted(.byteCount(style: .file)))
            }.font(.headline)
            Text(tr(plan.returning ? "tool.returnInfo" : "tool.verify")).foregroundStyle(.secondary)
        } else if let pair {
            path(tr("tool.source"), pair.source.url)
            path(tr("tool.target"), pair.parent.url)
            Text(tr("tool.collectInfo"))
            if !pair.conflicts.isEmpty {
                Text(tr("tool.conflicts") + " · " + pair.conflicts.prefix(4).joined(separator: ", "))
                    .foregroundStyle(.orange).lineLimit(3)
            }
        } else if case .bringBack(let link) = tool {
            path(tr("tool.source"), link.source.url)
            path(tr("tool.parent"), link.url)
            Text(tr("tool.returnInfo"))
        } else {
            Text(tr(tool.id == "tool.move" ? "tool.moveInfo" : "tool.collectInfo"))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            picker(tr("tool.source"), $source, allowCreate: false)
            picker(tr("tool.target"), $destination, allowCreate: true)
        }
    }

    private func picker(_ title: String, _ selection: Binding<URL?>, allowCreate: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(selection.wrappedValue?.path ?? tr("add.unselected"))
                    .lineLimit(2).truncationMode(.middle).foregroundStyle(.secondary)
            }
            Spacer()
            Button(tr("action.choose")) {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = allowCreate
                panel.title = title
                if panel.runModal() == .OK { selection.wrappedValue = panel.url; issue = nil }
            }.accessibilityLabel(title)
        }.padding(12).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
            .disabled(running)
    }

    private func path(_ title: String, _ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(url.path).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                .foregroundStyle(.secondary).help(url.path)
        }
    }

    @ViewBuilder private func review(_ job: Transfer) -> some View {
        Text(tr("review." + job.phase.rawValue)).fixedSize(horizontal: false, vertical: true)
        path(tr("tool.parent"), job.local)
        if job.returning { path(tr("tool.source"), job.source.url) }
        else { path(tr("tool.to"), job.output) }
        if job.phase == .review || job.phase == .recycling {
            if !job.returning { path(tr("review.backup"), job.backup) }
            Button(tr("action.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([job.backup]) }
        } else {
            path(tr("review.stage"), job.stage)
        }
    }

    @ViewBuilder private func catalog(_ link: FolderLink) -> some View {
        path(link.name, link.source.url)
        Text(tr("index.info")).foregroundStyle(.secondary)
        if let index {
            Text(index.captured.formatted() + " · " + index.items.count.formatted() + " " + tr("tool.items"))
                .font(.callout.weight(.medium))
            TextField(tr("index.search"), text: $search).textFieldStyle(.roundedBorder)
            let items = index.search(search)
            List(items) { item in
                HStack {
                    Label(item.path, systemImage: item.directory ? "folder" : "doc")
                        .textSelection(.enabled).lineLimit(1).truncationMode(.middle).help(item.path)
                    Spacer()
                    if !item.directory {
                        Text(Int64(item.bytes).formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
                    }
                }
            }
            .overlay { if items.isEmpty { Text(tr("index.empty")).foregroundStyle(.secondary) } }
            .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder private var controls: some View {
        switch tool {
        case .index(let link):
            if index != nil {
                Button(tr("index.clear")) {
                    perform {
                        try await model.library.clearIndex(link.id)
                        index = nil
                    }
                }
            }
            Button(tr("index.capture")) {
                perform { index = try await model.library.capture(link.id) }
            }.keyboardShortcut(.defaultAction)
                .task { do { index = try await model.library.index(link.id) } catch { issue = .storage } }
        case .review(let job):
            switch job.phase {
            case .review:
                Button(tr("review.undo")) { resolve(job, .undo) }
                if !job.returning {
                    Button(tr("review.recycle")) { confirmTrash = true }
                }
                Button(tr("review.keep")) { resolve(job, .keep) }.keyboardShortcut(.defaultAction)
            case .copying: Button(tr("review.abandon")) { resolve(job, .abandon) }
            default:
                if job.phase == .prepared { Button(tr("review.abandon")) { resolve(job, .abandon) } }
                if job.actions.contains(.keep) { Button(tr("review.keep")) { resolve(job, .keep) } }
                Button(tr("review.resume")) { resolve(job, .resume) }
            }
        default:
            if plan != nil || pair != nil {
                Button(tr("tool.back")) { plan = nil; pair = nil; issue = nil }
                Button(tr(pair == nil ? "tool.confirm" : "add.create")) { submit(preview: false) }
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(tr("tool.preview")) { submit(preview: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(tool.id != "tool.return" && (source == nil || destination == nil))
            }
        }
    }

    private func submit(preview: Bool) {
        perform {
            switch tool {
            case .bringBack(let link):
                plan = try await model.library.bringBack(link.id, preview: preview, expecting: plan?.planID())
            case .move:
                guard let source, let destination else { return }
                plan = try await model.library.move(source, to: destination, preview: preview, expecting: plan?.planID())
            case .collect:
                guard let source, let destination else { return }
                let selected = try pair ?? CollectionPair(source: FolderAnchor(folder: source),
                                                          parent: FolderAnchor(folder: destination))
                pair = try await model.library.collect(selected, preview: preview)
            default: return
            }
            if !preview {
                model.filter = .all
                model.search = ""
                dismiss()
            }
        }
    }

    private func resolve(_ job: Transfer, _ action: TransferAction) {
        perform {
            try await model.library.resolve(job.id, action: action)
            dismiss()
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard task == nil else { return }
        issue = nil
        task = Task {
            defer { task = nil }
            do { try await action() }
            catch is CancellationError { issue = .cancelled }
            catch { issue = error as? LinkProblem ?? .inaccessible }
            await model.reload()
        }
    }
}
