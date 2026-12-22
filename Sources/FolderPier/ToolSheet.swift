import SwiftUI
import PierCore

struct ToolSheet: View {
    let model: LibraryModel
    let tool: Tool
    @Environment(\.dismiss) private var dismiss
    @State private var plan: Transfer?
    @State private var task: Task<Void, Never>?
    @State private var issue: LinkProblem?
    @State private var confirmTrash = false
    @State private var index: OfflineIndex?
    @State private var search = ""
    @State private var saved = false

    @State private var discardPath: URL?

    init(model: LibraryModel, tool: Tool, initialIssue: LinkProblem? = nil) {
        self.model = model
        self.tool = tool
        _issue = State(initialValue: initialIssue)
    }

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
        .alert(tr("review.discard"), isPresented: .init(get: { discardPath != nil },
                set: { if !$0 { discardPath = nil } }), presenting: discardPath) { _ in
            Button(tr("action.cancel"), role: .cancel) {}
            Button(tr("review.discard"), role: .destructive) {
                if case .review(let job) = tool { resolve(job, .discard) }
            }
        } message: { path in Text(tr("review.discardInfo") + "\n\n" + path.path) }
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
        } else if case .bringBack(let link) = tool {
            path(tr("tool.source"), link.source.url)
            path(tr("tool.parent"), link.url)
            Text(tr("tool.returnInfo"))
        }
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
            path(tr("review.stage"), job.incompleteCopy ?? job.stage)
            if let candidate = job.incompleteCopy {
                HStack {
                    Button(tr("action.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([candidate]) }
                    Button(tr("review.discard"), role: .destructive) { discardPath = candidate }
                        .disabled(running)
                }
            }
        }
    }

    private func online(_ link: FolderLink) -> Bool {
        model.entries.contains { $0.id == link.id && $0.problem == nil }
    }

    @ViewBuilder private func catalog(_ link: FolderLink) -> some View {
        path(link.name, link.source.url)
        Text(tr("index.info")).foregroundStyle(.secondary)
        if let entry = model.entries.first(where: { $0.id == link.id }) {
            if entry.problem == nil {
                Button(tr("action.open")) { model.open(link) }
            } else if entry.problem == .offline {
                Label(tr("image.missing") + " “" + link.source.volumeName + "”", systemImage: "externaldrive")
            } else if let problem = entry.problem { Text(problem.message).foregroundStyle(.orange) }
        }
        if let index {
            Text(tr(saved ? "index.saved" : "index.live") + " · " + index.captured.formatted() + " · " +
                 index.items.count.formatted() + " " + tr("tool.items"))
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
                    if online(link) {
                        Button {
                            perform {
                                let url = try await model.library.revealURL(link.id, item: item)
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                        } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.borderless).help(tr("action.reveal")).accessibilityLabel(tr("action.reveal"))
                            .disabled(running)
                    }
                }
                .opacity(online(link) ? 1 : 0.6)
            }
            .overlay { if items.isEmpty { Text(tr("index.empty")).foregroundStyle(.secondary) } }
            .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder private var controls: some View {
        switch tool {
        case .index(let link):
            if saved {
                Button(tr("index.clear")) {
                    perform {
                        try await model.library.clearIndex(link.id)
                        index = nil
                        saved = false
                    }
                }
            }
            Button(tr(saved ? "index.capture" : "index.save")) {
                perform {
                    index = try await model.library.capture(link.id)
                    saved = true
                }
            }.keyboardShortcut(.defaultAction).disabled(!online(link))
                .task(id: online(link)) {
                    do {
                        index = try await model.library.index(link.id)
                        saved = index != nil
                        if !saved && link.isFolder && online(link) {
                            index = try await model.library.capture(link.id, preview: true)
                        }
                    } catch { issue = error as? LinkProblem ?? .storage }
                }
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
            if plan != nil {
                Button(tr("tool.back")) { plan = nil; issue = nil }
                Button(tr("tool.confirm")) { submit(preview: false) }
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(tr("tool.preview")) { submit(preview: true) }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func submit(preview: Bool) {
        perform {
            switch tool {
            case .bringBack(let link):
                plan = try await model.library.bringBack(link.id, preview: preview, expecting: plan?.planID())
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
            if !job.returning && job.usesFolder == true && (action == .keep || action == .recycle),
               await FolderMount.status().problem == nil {
                do { try await model.library.setMounted(job.id, connected: true) }
                catch { model.problem = error as? LinkProblem ?? .mountFailed }
            }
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
            if case .bringBack = tool, model.transfer != nil { model.problem = issue; dismiss() }
        }
    }
}
