import CoreServices
import Foundation

/// Any change, including a coalesced or dropped event, requests a full
/// comparison of immediate children. The stream lives only with the app.
final class CollectionEvents {
    private final class Sink {
        let changed: @Sendable () -> Void
        init(_ changed: @escaping @Sendable () -> Void) { self.changed = changed }
    }

    private let sink: Sink
    private var stream: FSEventStreamRef?

    init(paths: [String], changed: @escaping @Sendable () -> Void) throws {
        sink = Sink(changed)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(sink).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
        guard let stream = FSEventStreamCreate(nil, { _, pointer, _, _, _, _ in
            guard let pointer else { return }
            Unmanaged<Sink>.fromOpaque(pointer).takeUnretainedValue().changed()
        }, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.4, flags)
        else { throw CocoaError(.fileReadUnknown) }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            throw CocoaError(.fileReadNoPermission)
        }
        self.stream = stream
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
