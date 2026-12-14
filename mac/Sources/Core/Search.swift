import Foundation

/// One search: asks Spotlight and the filename index at the same time, and streams
/// matching items back as they arrive, without duplicates. Cancel it by calling
/// `cancel()` (typing a new letter does this).
public final class Search {
    public struct Hit {
        public let path: String
        public let entry: Entry
    }

    public let query: String
    public let scope: String
    public var onHits: (([Hit]) -> Void)?
    public var onDone: ((Double) -> Void)?           // ms until both sources finished
    public var limit = 5000

    private var seen = Set<String>()
    private var mdQuery: NSMetadataQuery?
    private var mdTaken = 0
    private var cancelled = false
    private var pendingSources = 0
    private let started = DispatchTime.now().uptimeNanoseconds
    private let statQueue = DispatchQueue(label: "filescout.search.stat", qos: .userInitiated)
    private let index: NameIndex?
    private var observers: [NSObjectProtocol] = []

    public init(query: String, scope: String, index: NameIndex?) {
        self.query = query
        self.scope = scope
        self.index = index
    }

    /// Call on the main thread.
    public func start() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { onDone?(0); return }
        pendingSources = 1
        startSpotlight(q)
        if let index = index, index.root(covering: scope) != nil || !index.roots().filter({ $0.hasPrefix(scope) }).isEmpty {
            pendingSources += 1
            let scope = self.scope
            statQueue.async { [weak self] in
                let paths = index.search(q, scope: scope, isCancelled: { self?.cancelled ?? true })
                self?.deliver(paths: paths, fromIndex: true)
            }
        }
    }

    public func cancel() {
        cancelled = true
        mdQuery?.stop()
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers.removeAll()
        mdQuery = nil
    }

    private func startSpotlight(_ q: String) {
        let md = NSMetadataQuery()
        // Name contains the text, any case, any accents.
        md.predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(q)*")
        md.searchScopes = [URL(fileURLWithPath: scope)]
        md.notificationBatchingInterval = 0.05
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .NSMetadataQueryGatheringProgress, object: md, queue: .main) { [weak self] _ in
            self?.drainSpotlight(final: false)
        })
        observers.append(nc.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: md, queue: .main) { [weak self] _ in
            self?.drainSpotlight(final: true)
        })
        mdQuery = md
        if !md.start() { finishSource() }
    }

    private func drainSpotlight(final: Bool) {
        guard let md = mdQuery, !cancelled else { return }
        md.disableUpdates()
        let count = min(md.resultCount, limit)
        var paths = [String]()
        if mdTaken < count {
            for i in mdTaken..<count {
                if let item = md.result(at: i) as? NSMetadataItem,
                   let p = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                    paths.append(p)
                }
            }
            mdTaken = count
        }
        md.enableUpdates()
        if final { md.stop() }
        deliver(paths: paths, fromIndex: false, finishesSource: final)
    }

    /// Stats new paths off the main thread, then hands them to `onHits` on main.
    private func deliver(paths: [String], fromIndex: Bool, finishesSource: Bool? = nil) {
        let finishes = finishesSource ?? fromIndex
        statQueue.async { [weak self] in
            guard let self = self else { return }
            var hits = [Hit]()
            for p in paths where !self.cancelled {
                if let e = Entry.stat(path: p) { hits.append(Hit(path: p, entry: e)) }
            }
            DispatchQueue.main.async {
                guard !self.cancelled else { return }
                let fresh = hits.filter { self.seen.insert($0.path).inserted }
                let room = max(0, self.limit - (self.seen.count - fresh.count))
                if !fresh.isEmpty { self.onHits?(Array(fresh.prefix(room))) }
                if finishes { self.finishSource() }
            }
        }
    }

    private func finishSource() {
        pendingSources -= 1
        if pendingSources == 0 {
            onDone?(Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6)
        }
    }
}
