import SwiftUI
import PierCore

struct LibraryView: View {
    @Bindable var model: LibraryModel
    @State private var targeted = false

    var body: some View {
        NavigationSplitView {
            List(selection: $model.filter) {
                Section(tr("sidebar.library")) {
                    category(.all, tr("sidebar.all"))
                    category(.available, tr("status.available"))
                    category(.offline, tr("status.offline"))
                    category(.attention, tr("sidebar.attention"))
                }
                if !model.drives.isEmpty {
                    Section(tr("sidebar.drives")) {
                        ForEach(model.drives, id: \.volumeID) { drive in
                            category(.drive(drive.volumeID), drive.volumeName)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 188, ideal: 212, max: 260)
            .safeAreaInset(edge: .bottom) {
                Label(tr("sidebar.local"), systemImage: "lock")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
        } detail: {
            VStack(spacing: 0) {
                if let job = model.transfer {
                    HStack {
                        Label(job.name, systemImage: "arrow.left.arrow.right.circle.fill")
                            .lineLimit(1).font(.headline)
                        Spacer()
                        Button(tr("tool.review")) { model.tool = .review(job) }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(14).background(.tint.opacity(0.1))
                }
                content
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .overlay {
                    if targeted {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                            .padding(12)
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    guard urls.count == 1, let url = urls.first, url.isFileURL,
                          model.canCreate else { return false }
                    model.request = LinkRequest(source: url)
                    return true
                } isTargeted: { targeted = $0 }
                .navigationTitle("FolderPier")
                .toolbar {
                    ToolbarItem {
                        Button(tr("action.refresh"), systemImage: "arrow.clockwise") { model.refresh() }
                            .help(tr("action.refresh")).keyboardShortcut("r")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button(tr("tool.move"), systemImage: "externaldrive.badge.plus") { model.request = LinkRequest(source: nil, move: true) }
                            Button(tr("image.add"), systemImage: "folder.badge.plus") { model.tool = .image }
                            Divider()
                            Button(tr("finder.setup"), systemImage: "folder") { model.finderSetup() }
                        } label: { Label(tr("tool.more"), systemImage: "folder.badge.gearshape") }
                            .disabled(!model.canCreate).help(tr("tool.more"))
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button(tr("add.title"), systemImage: "plus") {
                            model.request = LinkRequest(source: nil)
                        }
                        .help(tr("add.title")).disabled(!model.canCreate)
                    }
                }
        }
        .sheet(item: $model.request) { request in
            LinkEditor(model: model, initialSource: request.source, moving: request.move)
        }
        .sheet(item: $model.tool) { tool in
            if case .image = tool { ImageEditor(model: model) }
            else { ToolSheet(model: model, tool: tool) }
        }
        .alert(tr("error.title"), isPresented: .init(
            get: { model.problem != nil }, set: { if !$0 { model.problem = nil } }
        )) {
            Button(tr("action.ok"), role: .cancel) {}
        } message: { Text(model.problem?.message ?? "") }
        .alert(tr("forget.title"), isPresented: .init(
            get: { model.forgetting != nil }, set: { if !$0 { model.forgetting = nil } }
        ), presenting: model.forgetting) { link in
            Button(tr(link.isFolder ? "forget.folder" : "forget.shortcut"), role: .destructive) {
                model.forget(link, remove: true)
            }
            if !link.isFolder {
                Button(tr("forget.record")) { model.forget(link, remove: false) }
            }
            Button(tr("action.cancel"), role: .cancel) {}
        } message: { link in
            Text(link.url.path + "\n\n" + tr(link.isFolder ? "forget.folderInfo" : "forget.detail") + "\n" + link.source.path)
        }
    }

    private func category(_ filter: LibraryFilter, _ title: String) -> some View {
        Label(title, systemImage: filter.symbol)
            .lineLimit(1)
            .badge(model.count(for: filter))
            .tag(filter)
    }

    @ViewBuilder private var content: some View {
        if model.loading {
            VStack(spacing: 12) {
                ProgressView()
                Text(tr("library.checking")).font(.headline)
                Text(tr("library.accessHint")).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).frame(maxWidth: 350)
            }
        } else if model.readFailed {
            ContentUnavailableView {
                Label(tr("error.title"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(LinkProblem.storage.message)
            } actions: {
                Button(tr("action.refresh")) { model.refresh() }
            }
        } else if model.entries.isEmpty && model.collections.isEmpty && model.images.isEmpty && model.filter == .all {
            VStack(spacing: 14) {
                PierArtwork().frame(width: 188, height: 136)
                Text(tr("welcome.title")).font(.system(size: 26, weight: .semibold))
                Text(tr("welcome.detail"))
                    .foregroundStyle(.secondary).lineSpacing(3)
                    .multilineTextAlignment(.center).frame(maxWidth: 366)
                Button {
                    model.request = LinkRequest(source: nil)
                } label: {
                    Label(tr("add.title"), systemImage: "plus").frame(minWidth: 145)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 8)
                .disabled(!model.canCreate)
                Text(tr("welcome.drop")).font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 18) {
                    Button(tr("tool.move")) { model.request = LinkRequest(source: nil, move: true) }
                }.buttonStyle(.link).disabled(!model.canCreate)
            }
            .padding(28)
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text(tr("library.title")).font(.title2.weight(.semibold))
                    Spacer()
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField(tr("search.hint"), text: $model.search).textFieldStyle(.plain)
                        if !model.search.isEmpty {
                            Button(tr("search.clear"), systemImage: "xmark.circle.fill") { model.search = "" }
                                .labelStyle(.iconOnly).buttonStyle(.plain)
                        }
                    }
                    .padding(7).frame(maxWidth: 220)
                    .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                }.padding(.horizontal, 24).padding(.vertical, 16)
                let collections = model.filteredCollections
                let images = model.filteredImages
                if model.filtered.isEmpty && collections.isEmpty && images.isEmpty {
                    ContentUnavailableView(tr("search.empty"), systemImage: "folder.badge.questionmark")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(images) { entry in ImageRow(entry: entry, model: model) }
                            if !collections.isEmpty {
                                Text(tr("collection.title")).font(.headline)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                ForEach(collections) { pair in CollectionRow(pair: pair, model: model) }
                            }
                            ForEach(model.filtered) { entry in LinkRow(entry: entry, model: model) }
                        }.padding(.horizontal, 24).padding(.bottom, 22)
                    }
                }
            }
        }
    }
}

private struct LinkRow: View {
    let entry: Entry
    let model: LibraryModel
    private var link: FolderLink { entry.link }
    private var tone: Color {
        switch entry.problem {
        case nil: entry.mounted ? .teal : .secondary
        case .offline: .secondary
        default: .orange
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill").font(.system(size: 31))
                    .foregroundStyle(entry.problem == .offline ? Color.secondary.opacity(0.5) : .accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(link.name).font(.headline).lineLimit(1).truncationMode(.middle).help(link.name)
                    Label(entry.status, systemImage: entry.mounted ? "checkmark.circle.fill" : "circle.dotted")
                        .foregroundStyle(tone).font(.callout)
                }
                Spacer()
                if link.isFolder {
                    Button(tr("folder.files")) { model.tool = .index(link) }
                    if entry.problem == nil {
                        Button(tr(entry.mounted ? "folder.disconnect" : "folder.connect")) {
                            model.setMounted(link, connected: !entry.mounted)
                        }.disabled(!model.canCreate)
                    }
                } else if entry.problem == nil {
                    Button(tr("action.open")) { model.open(link) }
                }
                Menu {
                    if !link.isFolder { Button(tr("tool.index")) { model.tool = .index(link) } }
                    if link.isFolder && entry.problem == nil { Button(tr("action.open")) { model.open(link) } }
                    if entry.problem == nil {
                        Button(tr("tool.return")) { model.tool = .bringBack(link) }.disabled(!model.canCreate || entry.mounted)
                        Button(tr("action.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([link.url]) }
                    }
                    Button(tr("action.copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.url.path, forType: .string)
                    }
                    Divider()
                    Button(tr("action.forget")) { model.forgetting = link }.disabled(!model.canCreate || entry.mounted)
                } label: {
                    Label(tr("action.more"), systemImage: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .labelStyle(.iconOnly).fixedSize()
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                path(tr("tool.parent"), link.url.path, link.isFolder ? "folder" : "link")
                path(link.source.volumeName, link.source.path, "externaldrive")
            }
            if let problem = entry.problem {
                Text(problem.message).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(17).frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
    }

    private func path(_ title: String, _ path: String, _ icon: String) -> some View {
        GridRow {
            Label(title, systemImage: icon).foregroundStyle(.secondary).frame(maxWidth: 135, alignment: .leading)
            Text(path).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).help(path)
        }.font(.callout).lineLimit(1).truncationMode(.middle)
    }
}
