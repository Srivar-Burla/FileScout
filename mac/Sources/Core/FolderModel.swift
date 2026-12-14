import Foundation

/// The items of one open folder: streams them in, keeps them sorted, and applies
/// FSEvents changes one item at a time. All public state is read and changed on the
/// main thread; reading and sorting happen on background queues.
public final class FolderModel {
    public enum Update {
        case firstRows(ms: Double)         // first batch is on screen-ready
        case progress                      // more rows were appended
        case finished(ms: Double, count: Int)
        case changed                       // FSEvents edits were applied
        case failed(String)
    }

    public private(set) var path: String = ""
    public private(set) var entries: [Entry] = []
    public private(set) var isLoading = false
    public var showHidden = false { didSet { if oldValue != showHidden { reload() } } }
    public private(set) var order = SortOrder()

    public var onUpdate: ((Update) -> Void)?
    /// The names the last `.changed` update touched (added, removed or edited).
    public private(set) var lastChanged: Set<String> = []

    private var generation = 0
    private var watcher: FolderWatcher?
    private var all: [Entry] = []                // includes hidden items
    private let readQueue = DispatchQueue(label: "filescout.read", qos: .userInitiated)
    private let sortQueue = DispatchQueue(label: "filescout.sort", qos: .userInitiated)

    public init() {}

    public func open(_ newPath: String) {
        path = (newPath as NSString).standardizingPath
        reload()
    }

    public func reload() {
        generation += 1
        let gen = generation
        let target = path
        let order = self.order
        let showHidden = self.showHidden
        let started = DispatchTime.now().uptimeNanoseconds
        func ms() -> Double { Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6 }

        isLoading = true
        entries = []
        all = []
        watcher?.stop()
        watcher = nil

        readQueue.async { [weak self] in
            var pending = [Entry]()
            var sentFirst = false
            var lastFlush = DispatchTime.now().uptimeNanoseconds
            var everything = [Entry]()
            let alive: () -> Bool = { [weak self] in
                // Reading the generation from another thread is a benign race: it only
                // ever grows, and a stale read just means one extra batch.
                self?.generation == gen
            }
            do {
                try DirReader.read(path: target, isCancelled: { !alive() }) { batch in
                    everything.append(contentsOf: batch)
                    pending.append(contentsOf: batch.filter { showHidden || !$0.hidden })
                    let now = DispatchTime.now().uptimeNanoseconds
                    if !sentFirst {
                        sentFirst = true
                        var first = pending
                        order.sort(&first)
                        pending.removeAll()
                        lastFlush = now
                        DispatchQueue.main.async {
                            guard let self = self, self.generation == gen else { return }
                            self.entries = first
                            self.onUpdate?(.firstRows(ms: ms()))
                        }
                    } else if now - lastFlush > 80_000_000 {
                        // Append unsorted while streaming; the final sort tidies up.
                        let chunk = pending
                        pending.removeAll()
                        lastFlush = now
                        DispatchQueue.main.async {
                            guard let self = self, self.generation == gen else { return }
                            self.entries.append(contentsOf: chunk)
                            self.onUpdate?(.progress)
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self = self, self.generation == gen else { return }
                    self.isLoading = false
                    self.onUpdate?(.failed(String(describing: error)))
                }
                return
            }
            guard alive() else { return }
            var visible = showHidden ? everything : everything.filter { !$0.hidden }
            order.sort(&visible)
            DispatchQueue.main.async {
                guard let self = self, self.generation == gen else { return }
                self.all = everything
                self.entries = visible
                self.isLoading = false
                self.startWatching()
                self.onUpdate?(.finished(ms: ms(), count: visible.count))
            }
        }
    }

    public func setOrder(_ newOrder: SortOrder) {
        guard newOrder != order else { return }
        order = newOrder
        let gen = generation
        let snapshot = entries
        sortQueue.async { [weak self] in
            var sorted = snapshot
            newOrder.sort(&sorted)
            DispatchQueue.main.async {
                guard let self = self, self.generation == gen, self.order == newOrder else { return }
                self.entries = sorted
                self.onUpdate?(.changed)
            }
        }
    }

    // MARK: FSEvents

    private func startWatching() {
        let root = path
        watcher = FolderWatcher(root: root) { [weak self] change in
            guard let self = self, self.path == root else { return }
            switch change {
            case .rescan:
                self.reload()
            case .paths(let paths):
                self.apply(paths)
            }
        }
    }

    /// Applies changed paths that are direct children of this folder: each one is
    /// stat'ed and inserted, replaced or removed in place.
    private func apply(_ paths: [String]) {
        let base = path == "/" ? "/" : path + "/"
        var names = Set<String>()
        for p in paths where p.hasPrefix(base) {
            let rest = p.dropFirst(base.count)
            if rest.isEmpty { continue }
            if let slash = rest.firstIndex(of: "/") {
                // Something changed inside a child folder: that folder's date may change.
                names.insert(String(rest[..<slash]))
            } else {
                names.insert(String(rest))
            }
        }
        if names.isEmpty { return }
        var changed = false
        for name in names {
            let fresh = Entry.stat(path: base + name)
            if let i = all.firstIndex(where: { $0.name == name }) { all.remove(at: i) }
            if let i = entries.firstIndex(where: { $0.name == name }) { entries.remove(at: i); changed = true }
            if let e = fresh {
                all.append(e)
                if showHidden || !e.hidden {
                    entries.insert(e, at: order.insertionIndex(of: e, in: entries))
                    changed = true
                }
            }
        }
        if changed { lastChanged = names; onUpdate?(.changed) }
    }
}
