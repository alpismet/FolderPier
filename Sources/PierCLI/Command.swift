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
    let invocation = "folderpier [--library DIRECTORY] [--apply] COMMAND [ARGUMENTS...]"
    let writePolicy = "Changes require --apply before the command. Without it, writes are previews."
    let operations: [String: CommandSpec] = [
        "help": .init(), "list": .init(), "drives": .init(), "status": .init(["linkID"]),
        "link": .init(["sourceFolder", "parentFolder", "name"], writes: true),
        "repair": .init(["linkID"], writes: true), "forget": .init(["linkID"], writes: true),
        "open": .init(["linkID"], writes: true), "reveal": .init(["linkID"], writes: true),
        "move": .init(["sourceFolder", "destinationFolder"], writes: true),
        "return": .init(["linkID"], writes: true),
        "resolve": .init(["transferID", "resume|undo|keep|recycle|abandon"], writes: true),
        "capture": .init(["linkID"], writes: true), "clear": .init(["linkID"], writes: true),
        "search": .init(["linkID|all", "query"], writes: false),
        "collect": .init(["sourceFolder", "parentFolder"], writes: true),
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
    let paths: [String]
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
        let name = args.popFirst() ?? "help"
        let command = name == "--help" ? "help" : name
        let schema = Commands()
        guard let spec = schema.operations[command], spec.arguments.count == args.count,
              !apply || spec.changesState else { throw LinkProblem.invalidRequest }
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
        case "list": try await respond(library.snapshot())
        case "drives":
            let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                                options: .skipHiddenVolumes) ?? []
            try respond(volumes.compactMap { try? FolderAnchor(folder: $0) })
        case "status", "reveal", "open":
            let id = try identifier()
            guard let entry = try await library.entries().first(where: { $0.id == id })
            else { throw LinkProblem.notFound }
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
            try await library.add(link, preview: preview)
            try respond(link)
        case "repair", "forget", "clear":
            let id = try identifier()
            if command == "repair" { try await library.repair(id, preview: preview) }
            if command == "forget" { try await library.forget(id, preview: preview) }
            if command == "clear" { try await library.clearIndex(id, preview: preview) }
            try respond(id)
        case "move", "return":
            let job: Transfer
            if command == "move" { job = try await library.move(url(0), to: url(1), preview: preview) }
            else { job = try await library.bringBack(identifier(), preview: preview) }
            try respond(TransferResult(transfer: job, paths: job.paths))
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
        case "collect":
            let pair = try CollectionPair(source: FolderAnchor(folder: url(0)), parent: FolderAnchor(folder: url(1)))
            try await respond(library.collect(pair, preview: preview))
        case "collection":
            guard let action = CollectionAction(rawValue: inputs[1]) else { throw LinkProblem.invalidRequest }
            try await respond(library.collection(identifier(), action: action, preview: preview))
        default: throw LinkProblem.invalidRequest
        }
        if apply && store == LinkLibrary.defaultFolder {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("com.ismetalp.FolderPier.changed"), object: nil, userInfo: nil, deliverImmediately: true
            )
        }
    }
}
