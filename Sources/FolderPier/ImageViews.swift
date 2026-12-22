import SwiftUI
import PierCore
import UniformTypeIdentifiers

struct ImageRow: View {
    let entry: ImageEntry
    let model: LibraryModel
    @State private var confirming = false
    private var folder: ImageFolder { entry.folder }
    private var online: Bool { entry.problem == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill").font(.system(size: 32))
                    .foregroundStyle(online ? Color.accentColor : Color.secondary.opacity(0.42))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "link.circle.fill").font(.system(size: 17))
                            .symbolRenderingMode(.palette).foregroundStyle(.black, online ? Color.green : .gray)
                            .offset(x: 4, y: 1)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(folder.name).font(.headline)
                        if folder.showDrive {
                            Label(folder.imageDirectory.volumeName, systemImage: "externaldrive")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Text(entry.problem.map { $0 == .offline ? tr("status.offline") : tr("sidebar.attention") }
                         ?? tr("status.available"))
                        .foregroundStyle(online ? Color.green : .secondary).font(.callout)
                }
                Spacer()
                if online || (entry.problem == .offline && entry.sourceAvailable) {
                    Button(tr(online ? "image.disconnect" : "image.connect")) {
                        model.updateImage(folder, online ? .disconnect : .connect)
                    }
                }
                Menu {
                    Button(tr("image.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) }
                    Toggle(tr("image.showDrive"), isOn: Binding(get: { folder.showDrive }, set: {
                        model.updateImage(folder, $0 ? .showDrive : .hideDrive)
                    }))
                    if entry.problem == .offline {
                        Divider()
                        Button(tr("image.forget")) { confirming = true }
                    }
                } label: { Label(tr("action.more"), systemImage: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).labelStyle(.iconOnly).menuIndicator(.hidden).fixedSize()
            }
            Divider()
            Label(folder.url.path, systemImage: "folder").textSelection(.enabled)
            Label(folder.image.path, systemImage: "externaldrive").textSelection(.enabled)
            if let issue = entry.problem {
                let message = tr(entry.sourceAvailable ? "image.insert" : "image.missing")
                Text(issue == .offline ? message + " “" + folder.imageDirectory.volumeName + "”"
                     : issue.message).foregroundStyle(.secondary)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if let date = folder.captured {
                    Text(tr("tool.index") + " · " + date.formatted() + " · " + folder.count.formatted())
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .lineLimit(1).truncationMode(.middle)
        .padding(17).frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
        .disabled(!model.canCreate)
        .alert(tr("image.forget"), isPresented: $confirming) {
            Button(tr("action.cancel"), role: .cancel) {}
            Button(tr("image.forget")) { model.updateImage(folder, .forget) }
        } message: { Text(tr("image.forgetInfo")) }
    }
}

struct ImageEditor: View {
    let model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var image: URL?
    @State private var parent: URL?
    @State private var name = ""
    @State private var preview: ImageFolder?
    @State private var problem: LinkProblem?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("image.add")).font(.title2.bold())
            Text(tr("image.description")).fixedSize(horizontal: false, vertical: true)
            if let preview {
                Text(preview.image.path).textSelection(.enabled)
                Text(preview.url.path).textSelection(.enabled)
                Text(tr("image.review")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                path(tr("image.file"), isImage: true, url: image)
                path(tr("add.parent"), isImage: false, url: parent)
                TextField(tr("add.name"), text: $name)
            }
            if let problem {
                Text(problem.message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button(tr("action.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                if preview != nil {
                    Button(tr("tool.back")) { preview = nil; problem = nil }
                }
                Button(tr(preview == nil ? "tool.preview" : "image.create")) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.isEmpty || parent == nil || image == nil)
            }
        }.padding(24).frame(width: 550).disabled(busy).interactiveDismissDisabled(busy)
    }

    private func path(_ title: String, isImage: Bool, url: URL?) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title).font(.headline)
                Text(url?.path ?? tr("add.unselected")).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button(tr("action.choose")) {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = !isImage
                panel.canChooseFiles = isImage
                panel.canCreateDirectories = !isImage
                panel.resolvesAliases = false
                if isImage, let type = UTType(filenameExtension: "sparseimage") {
                    panel.allowedContentTypes = [type]
                }
                guard panel.runModal() == .OK, let chosen = panel.url else { return }
                if isImage {
                    image = chosen
                    if name.isEmpty { name = chosen.deletingPathExtension().lastPathComponent }
                } else { parent = chosen }
                problem = nil
            }.accessibilityLabel(title)
        }
    }

    private func submit() {
        guard let image, let parent, !busy else { return }
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do {
                if let preview {
                    _ = try await model.library.addImage(preview)
                    model.filter = .all
                    model.search = ""
                    await model.reload()
                    dismiss()
                } else {
                    let item = try ImageFolder(image: image, parent: parent, name: name)
                    preview = try await model.library.addImage(item, preview: true)
                }
            } catch { problem = error as? LinkProblem ?? .inaccessible }
        }
    }
}
