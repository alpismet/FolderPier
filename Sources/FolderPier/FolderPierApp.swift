import SwiftUI
import PierCore

@main
struct FolderPierApp: App {
    @State private var model = LibraryModel()

    var body: some Scene {
        Window("FolderPier", id: "library") {
            LibraryView(model: model)
                .frame(minWidth: 760, minHeight: 490)
                .onOpenURL { model.openReference($0) }
        }
        .defaultSize(width: 940, height: 630)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(tr("add.title")) { model.request = LinkRequest(source: nil) }
                    .keyboardShortcut("n")
                    .disabled(!model.canCreate)
                Button(tr("tool.move")) { model.tool = .move }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(!model.canCreate)
                Button(tr("tool.collect")) { model.tool = .collect }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                    .disabled(!model.canCreate)
                Button(tr("image.add")) { model.tool = .image }
                    .disabled(!model.canCreate)
            }
        }
        MenuBarExtra("FolderPier", systemImage: "folder.badge.gearshape") {
            PierMenu(model: model)
        }
    }
}

struct PierMenu: View {
    @Environment(\.openWindow) private var openWindow
    let model: LibraryModel

    var body: some View {
        Button(tr("menu.show")) { show() }
        Button(tr("add.title")) {
            show()
            model.request = LinkRequest(source: nil)
        }
        .disabled(!model.canCreate)
        if let transfer = model.transfer {
            Button(tr("tool.review")) {
                show()
                model.tool = .review(transfer)
            }
        }
        if !model.entries.isEmpty && !model.readFailed {
            Divider()
            ForEach(model.entries.prefix(10)) { entry in
                Button {
                    if entry.problem == nil {
                        model.open(entry.link)
                    } else {
                        show()
                    }
                } label: {
                    Label(entry.link.name + " · " + entry.status, systemImage: entry.problem == nil ? "folder" : "exclamationmark.circle")
                }
            }
        }
        Divider()
        Button(tr("action.refresh")) { model.refresh() }
        Button(tr("menu.quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
            .disabled(model.saving)
    }

    private func show() {
        openWindow(id: "library")
        NSApp.activate()
        model.refresh()
    }
}
