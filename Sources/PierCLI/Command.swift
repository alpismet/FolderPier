import AppKit
import Foundation
import PierCore

private struct CommandSpec: Codable {
    let arguments: [String]
    let changesState: Bool
    init(_ arguments: [String] = [], writes: Bool = false) {
        self.arguments = arguments
        changesState = writes
    }
}

private struct Commands: Encodable {
    let protocolVersion = 1
    let invocation = "folderpier [--library DIRECTORY] [--apply [--expect PLAN_ID]] COMMAND [ARGUMENTS...]"
    let writePolicy = "Changes require --apply before the command. Move and return also require --expect with the preview's result.planID. Use review to inspect the pending transfer."
    let operations: [String: CommandSpec] = [
        "help": .init(), "finder-status": .init(), "list": .init(), "drives": .init(), "status": .init(["linkID"]),
        "finder": .init([], writes: true), "review": .init(),
        "image-add": .init(["sparseImage", "projectParent", "name"], writes: true),
        "image": .init(["imageID", "connect|disconnect|showDrive|hideDrive|forget"], writes: true),
        "link": .init(["sourceFolder", "parentFolder", "name"], writes: true),
        "mount": .init(["linkID"], writes: true), "unmount": .init(["linkID"], writes: true),
        "forget-record": .init(["linkID"], writes: true), "forget": .init(["linkID"], writes: true),
        "open": .init(["linkID"], writes: true), "reveal": .init(["linkID"], writes: true),
        "copy": .init(["linkID", "project|original"], writes: true),
        "move": .init(["sourceFolder", "destinationFolder"], writes: true),
        "return": .init(["linkID"], writes: true),
        "resolve": .init(["transferID", "resume|undo|keep|recycle|discard|abandon"], writes: true),
        "capture": .init(["linkID"], writes: true), "clear": .init(["linkID"], writes: true),
        "search": .init(["linkID|all", "query"], writes: false),
        "collection": .init(["pairID", "sync|enable|pause|forget"], writes: true)
    ]
}

private struct Result<Value: Encodable>: Encodable {
    let protocolVersion = 1
    let ok = true
    let command: String
    let preview: Bool
    let result: Value
}

private struct Failure: Encodable {
    let protocolVersion = 1
    let ok = false
    let error: LinkProblem
}

private struct SearchResults: Encodable {
    let id: UUID
    let captured: Date
    let matches: [OfflineIndex.Item]
}

private struct TransferResult: Encodable {
    let transfer: Transfer
    let planID: String
    let paths: [String: String]
    let actions: [String]

    init(_ job: Transfer, preview: Bool = false) throws {
        transfer = job
        planID = try job.planID()
        var locations = ["local": job.local.path, "output": job.output.path, "stage": job.stage.path,
                 "backup": job.backup.path, "alternate": job.alternate.path]
        if let copy = job.incompleteCopy { locations["incomplete"] = copy.path }
        paths = locations
        actions = preview ? [] : job.actions.map(\.rawValue)
    }
}

@main
struct Command {
    static func main() async {
        do { try await run(Array(CommandLine.arguments.dropFirst())) }
        catch {
            let code = error as? LinkProblem ?? (error is CancellationError ? .cancelled : .inaccessible)
            try? write(Failure(error: code))
            exit(code == .invalidRequest ? 2 : 1)
        }
    }

    private static func write<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(value)
        data.append(10)
        try FileHandle.standardOutput.write(contentsOf: data)
    }

    @MainActor
    private static func run(_ arguments: [String]) async throws {
        var args = arguments[...]
        var store = LinkLibrary.defaultFolder
        if args.first == "--library" {
            args = args.dropFirst()
            guard let path = args.popFirst(), path.hasPrefix("/") else { throw LinkProblem.invalidRequest }
            store = URL(fileURLWithPath: path, isDirectory: true)
        }
        let apply = args.first == "--apply"
        if apply { args = args.dropFirst() }
        var expecting: String?
        if args.first == "--expect" {
            args = args.dropFirst()
            guard apply, let value = args.popFirst(), value.count == 64, value.allSatisfy(\.isHexDigit)
            else { throw LinkProblem.invalidRequest }
            expecting = value
        }
        let name = args.popFirst() ?? "help"
        let command = name == "--help" ? "help" : name
        let schema = Commands()
        guard let spec = schema.operations[command], spec.arguments.count == args.count,
              !apply || spec.changesState,
              (expecting != nil) == (apply && ["move", "return"].contains(command))
        else { throw LinkProblem.invalidRequest }
        let inputs = Array(args)
        let preview = spec.changesState && !apply
        let library = LinkLibrary(folder: store)
        func respond<T: Encodable>(_ result: T) throws {
            try write(Result(command: command, preview: preview, result: result))
        }
        func url(_ index: Int) throws -> URL {
            guard inputs[index].hasPrefix("/") else { throw LinkProblem.invalidRequest }
            return URL(fileURLWithPath: inputs[index], isDirectory: true)
        }
        func identifier() throws -> UUID {
            guard let id = UUID(uuidString: inputs[0]) else { throw LinkProblem.invalidRequest }
            return id
        }
        switch command {
        case "help": try respond(schema)
        case "finder-status": try await respond(FolderMount.status())
        case "list": try await respond(library.snapshot())
        case "image-add":
            guard inputs[0].hasPrefix("/") else { throw LinkProblem.invalidRequest }
            let image = URL(fileURLWithPath: inputs[0], isDirectory: false)
            let folder = try ImageFolder(image: image, parent: url(1), name: inputs[2])
            try await respond(library.addImage(folder, preview: preview))
        case "image":
            guard let action = ImageAction(rawValue: inputs[1]) else { throw LinkProblem.invalidRequest }
            try await respond(library.image(identifier(), action: action, preview: preview))
        case "review":
            let job = try await library.snapshot().transfer
            try respond(job.map { try TransferResult($0) })
        case "finder":
            if apply { try await library.publishFinderStatus(create: true) }
            try await respond(library.finderDirectory.path)
        case "drives":
            let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                                options: .skipHiddenVolumes) ?? []
            try respond(volumes.compactMap { try? FolderAnchor(folder: $0) })
        case "status", "reveal", "open", "copy":
            let id = try identifier()
            guard let entry = try await library.entries().first(where: { $0.id == id })
            else { throw LinkProblem.notFound }
            if command == "copy" {
                guard ["project", "original"].contains(inputs[1]) else { throw LinkProblem.invalidRequest }
                let path = inputs[1] == "project" ? entry.link.url.path : entry.link.source.path
                if apply {
                    NSPasteboard.general.clearContents()
                    guard NSPasteboard.general.setString(path, forType: .string) else { throw LinkProblem.inaccessible }
                }
                try respond(path)
                return
            }
            if command != "status" {
                if let issue = entry.problem { throw issue }
                if apply {
                    if command == "open" {
                        guard NSWorkspace.shared.open(entry.link.source.url) else { throw LinkProblem.inaccessible }
                    } else { NSWorkspace.shared.activateFileViewerSelecting([entry.link.url]) }
                }
            }
            try respond(entry)
        case "link":
            let link = try FolderLink(source: FolderAnchor(folder: url(0)), parent: FolderAnchor(folder: url(1)),
                                      name: inputs[2])
            try await respond(library.show(link, connect: false, preview: preview))
        case "mount", "unmount":
            let id = try identifier()
            try await library.setMounted(id, connected: command == "mount", preview: preview)
            try respond(id)
        case "forget", "forget-record", "clear":
            let id = try identifier()
            if command != "clear" {
                try await library.forget(id, preview: preview, removePresentation: command == "forget")
            }
            if command == "clear" { try await library.clearIndex(id, preview: preview) }
            try respond(id)
        case "move", "return":
            let job: Transfer
            if command == "move" {
                job = try await library.move(url(0), to: url(1), preview: preview, expecting: expecting)
            } else {
                job = try await library.bringBack(identifier(), preview: preview, expecting: expecting)
            }
            try respond(TransferResult(job, preview: preview))
        case "resolve":
            guard let action = TransferAction(rawValue: inputs[1]) else { throw LinkProblem.invalidRequest }
            try await library.resolve(identifier(), action: action, preview: preview)
            try await respond(library.snapshot())
        case "capture":
            let index = try await library.capture(identifier(), preview: preview)
            try respond(["count": index.items.count, "limitBytes": OfflineIndex.maxBytes])
        case "search":
            let ids: [UUID]
            if inputs[0] == "all" { ids = try await library.entries().map(\.id) }
            else { ids = [try identifier()] }
            var results = [SearchResults]()
            for id in ids {
                if let index = try await library.index(id) {
                    results.append(SearchResults(id: id, captured: index.captured, matches: index.search(inputs[1])))
                }
            }
            try respond(results)
        case "collection":
            guard let action = CollectionAction(rawValue: inputs[1]), action != .automatic
            else { throw LinkProblem.invalidRequest }
            try await respond(library.collection(identifier(), action: action, preview: preview))
        default: throw LinkProblem.invalidRequest
        }
        if apply && command != "open" && command != "reveal" {
            _ = try? await library.publishFinderStatus()
        }
        if apply && store == LinkLibrary.defaultFolder {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("com.ismetalp.FolderPier.changed"), object: nil, userInfo: nil, deliverImmediately: true
            )
        }
    }
}
