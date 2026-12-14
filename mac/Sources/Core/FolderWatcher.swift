import Foundation
import CoreServices

/// Watches a folder tree with FSEvents and reports the individual paths that changed,
/// so callers can update just those items instead of reading the folder again.
public final class FolderWatcher {
    public enum Change {
        case paths([String])     // these paths were created, changed, renamed or removed
        case rescan(String)      // events were dropped; read this folder again
    }

    private var stream: FSEventStreamRef?
    private let handler: (Change) -> Void
    private let queue: DispatchQueue
    public let root: String

    /// `latency` is how long FSEvents may gather events before calling back.
    public init(root: String, latency: Double = 0.1, queue: DispatchQueue = .main,
                handler: @escaping (Change) -> Void) {
        self.root = root
        self.handler = handler
        self.queue = queue

        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes |
                           kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot)
        let callback: FSEventStreamCallback = { _, info, count, paths, eventFlags, _ in
            guard let info = info else { return }
            let me = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let arr = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            var changed = [String]()
            for i in 0..<count {
                let f = eventFlags[i]
                let mustScan = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped |
                                      kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged)
                if f & mustScan != 0 {
                    me.handler(.rescan(i < arr.count ? arr[i] : me.root))
                    continue
                }
                if i < arr.count { changed.append(arr[i]) }
            }
            if !changed.isEmpty { me.handler(.paths(changed)) }
        }
        stream = FSEventStreamCreate(kCFAllocatorDefault, callback, &ctx, [root] as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags)
        if let s = stream {
            FSEventStreamSetDispatchQueue(s, queue)
            FSEventStreamStart(s)
        }
    }

    public func stop() {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
        stream = nil
    }

    deinit { stop() }
}
