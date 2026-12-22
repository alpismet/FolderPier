import SwiftUI
import PierCore

struct CollectionRow: View {
    let pair: CollectionPair
    let model: LibraryModel
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "folder.badge.gearshape").font(.title)
                    .foregroundStyle(model.collectionProblems[pair.id.uuidString] == .offline
                        ? Color.secondary.opacity(0.5) : .teal)
                VStack(alignment: .leading) {
                    Text(pair.source.url.lastPathComponent).font(.headline)
                    Text(tr("collection.count") + " · " + pair.owned.count.formatted())
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if !pair.enabled { Text(tr("collection.paused")).foregroundStyle(.secondary) }
                Button(tr("collection.sync")) { model.update(pair, .sync) }
                Menu {
                    Button(tr(pair.enabled ? "collection.pause" : "collection.enable")) {
                        model.update(pair, pair.enabled ? .pause : .enable)
                    }
                    Button(tr("collection.forget")) { confirming = true }
                } label: { Label(tr("action.more"), systemImage: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
            }
            Divider()
            Label(pair.source.path, systemImage: "externaldrive").textSelection(.enabled)
            Label(pair.parent.path, systemImage: "folder").textSelection(.enabled)
            if let issue = model.collectionProblems[pair.id.uuidString] {
                Text(issue == .conflict ? tr("tool.conflicts") + " · " + pair.conflicts.prefix(5).joined(separator: ", ")
                     : issue.message).foregroundStyle(.orange).lineLimit(3)
            }
        }
        .lineLimit(1).truncationMode(.middle)
        .padding(17).frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
        .disabled(model.saving || model.transfer != nil)
        .alert(tr("collection.forget"), isPresented: $confirming) {
            Button(tr("action.cancel"), role: .cancel) {}
            Button(tr("collection.forget")) { model.update(pair, .forget) }
        } message: { Text(tr("collection.detail")) }
    }
}
