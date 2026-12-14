import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// A small SQLite filename index for folders Spotlight skips (hidden folders, excluded
/// locations, drives without a Spotlight index). Names are stored in an FTS5 table
/// with the trigram tokenizer, so "any part of a name" queries use the index instead
/// of scanning. Kept current by FSEvents while File Scout runs.
public final class NameIndex {
    private var db: OpaquePointer?
    private let lock = NSLock()
    private var watchers: [String: FolderWatcher] = [:]
    private let buildQueue = DispatchQueue(label: "filescout.index", qos: .utility)
    public private(set) var building: Set<String> = []

    public init(file: String) throws {
        let dir = (file as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        guard sqlite3_open_v2(file, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw ReadError(path: file, code: EIO)
        }
        exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA recursive_triggers=ON;")
        exec("CREATE TABLE IF NOT EXISTS files(id INTEGER PRIMARY KEY, path TEXT UNIQUE, name TEXT);")
        exec("CREATE VIRTUAL TABLE IF NOT EXISTS names USING fts5(name, content='files', content_rowid='id', tokenize='trigram');")
        exec("CREATE TRIGGER IF NOT EXISTS files_ai AFTER INSERT ON files BEGIN INSERT INTO names(rowid, name) VALUES (new.id, new.name); END;")
        exec("CREATE TRIGGER IF NOT EXISTS files_ad AFTER DELETE ON files BEGIN INSERT INTO names(names, rowid, name) VALUES ('delete', old.id, old.name); END;")
        exec("CREATE TABLE IF NOT EXISTS roots(path TEXT PRIMARY KEY, files INTEGER, built REAL);")
    }

    deinit { sqlite3_close(db) }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    /// Indexed roots, longest first.
    public func roots() -> [String] {
        lock.lock(); defer { lock.unlock() }
        var out = [String]()
        var st: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT path FROM roots", -1, &st, nil) == SQLITE_OK {
            while sqlite3_step(st) == SQLITE_ROW { out.append(String(cString: sqlite3_column_text(st, 0))) }
        }
        sqlite3_finalize(st)
        return out.sorted { $0.count > $1.count }
    }

    /// The indexed root that covers `path`, if any.
    public func root(covering path: String) -> String? {
        return roots().first { path == $0 || path.hasPrefix($0 == "/" ? "/" : $0 + "/") }
    }

    /// Walks `root` with getattrlistbulk and writes every name. Returns the item count.
    /// Commits in chunks and releases the lock between them, so searches keep working
    /// while a large folder is being indexed.
    @discardableResult
    public func build(root: String, isCancelled: () -> Bool = { false }) -> Int {
        lock.lock(); removeLocked(prefix: root); lock.unlock()
        var stack = [root]
        var count = 0
        var pending = [(String, String)]()
        func flush() {
            if pending.isEmpty { return }
            lock.lock(); defer { lock.unlock() }
            exec("BEGIN")
            var ins: OpaquePointer?
            sqlite3_prepare_v2(db, "INSERT OR IGNORE INTO files(path, name) VALUES(?, ?)", -1, &ins, nil)
            for (path, name) in pending {
                sqlite3_bind_text(ins, 1, path, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(ins, 2, name, -1, SQLITE_TRANSIENT)
                sqlite3_step(ins); sqlite3_reset(ins)
            }
            sqlite3_finalize(ins)
            exec("COMMIT")
            pending.removeAll(keepingCapacity: true)
        }
        while let dir = stack.popLast(), !isCancelled() {
            let base = dir == "/" ? "/" : dir + "/"
            _ = try? DirReader.read(path: dir, isCancelled: isCancelled) { batch in
                for e in batch {
                    let full = base + e.name
                    pending.append((full, e.name))
                    count += 1
                    if e.kind == .folder && !NameIndex.skip(e.name, parent: dir) { stack.append(full) }
                }
            }
            if pending.count >= 20_000 { flush() }
        }
        flush()
        lock.lock(); defer { lock.unlock() }
        var r: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO roots(path, files, built) VALUES(?, ?, ?)", -1, &r, nil)
        sqlite3_bind_text(r, 1, root, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(r, 2, Int64(count))
        sqlite3_bind_double(r, 3, Date().timeIntervalSince1970)
        sqlite3_step(r)
        sqlite3_finalize(r)
        return count
    }

    /// Folders not worth descending into (package internals of the system, volumes list).
    static func skip(_ name: String, parent: String) -> Bool {
        if parent == "/" && (name == "System" || name == "Volumes" || name == "dev" || name == "private") { return true }
        return name == ".Trashes" || name == ".Spotlight-V100" || name == ".fseventsd"
    }

    /// Builds the index for `root` in the background and keeps it current.
    public func buildInBackground(root: String, done: ((Int) -> Void)? = nil) {
        if building.contains(root) { return }
        building.insert(root)
        buildQueue.async { [weak self] in
            guard let self = self else { return }
            let n = self.build(root: root)
            DispatchQueue.main.async {
                self.building.remove(root)
                self.watch(root: root)
                done?(n)
            }
        }
    }

    /// Starts FSEvents updates for every indexed root (call once at launch).
    public func watchAll() { for r in roots() { watch(root: r) } }

    private func watch(root: String) {
        if watchers[root] != nil { return }
        watchers[root] = FolderWatcher(root: root, latency: 1.0, queue: buildQueue) { [weak self] change in
            guard let self = self else { return }
            switch change {
            case .rescan(let p): self.refresh(folder: p)
            case .paths(let ps): self.update(paths: ps)
            }
        }
    }

    /// Deletes `prefix` and everything under it, using the path index: children of
    /// "/a/b" sort between "/a/b/" and "/a/b0" ("0" is the byte after "/").
    private func removeLocked(prefix: String) {
        var st: OpaquePointer?
        sqlite3_prepare_v2(db, "DELETE FROM files WHERE path = ? OR (path >= ? AND path < ?)", -1, &st, nil)
        let lo = prefix == "/" ? "/" : prefix + "/"
        let hi = prefix == "/" ? "0" : prefix + "0"
        sqlite3_bind_text(st, 1, prefix, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(st, 2, lo, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(st, 3, hi, -1, SQLITE_TRANSIENT)
        sqlite3_step(st)
        sqlite3_finalize(st)
    }

    /// Applies FSEvents paths: a path that exists is (re)added, a missing one is removed
    /// with everything under it.
    public func update(paths: [String]) {
        lock.lock(); defer { lock.unlock() }
        exec("BEGIN")
        var ins: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT OR IGNORE INTO files(path, name) VALUES(?, ?)", -1, &ins, nil)
        for p in Set(paths) {
            removeLocked(prefix: p)
            if let e = Entry.stat(path: p) {
                sqlite3_bind_text(ins, 1, p, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(ins, 2, e.name, -1, SQLITE_TRANSIENT)
                sqlite3_step(ins); sqlite3_reset(ins)
                if e.kind == .folder {
                    // A folder moved in: index what's inside it.
                    var stack = [p]
                    while let dir = stack.popLast() {
                        _ = try? DirReader.read(path: dir) { batch in
                            for c in batch {
                                let full = dir + "/" + c.name
                                sqlite3_bind_text(ins, 1, full, -1, SQLITE_TRANSIENT)
                                sqlite3_bind_text(ins, 2, c.name, -1, SQLITE_TRANSIENT)
                                sqlite3_step(ins); sqlite3_reset(ins)
                                if c.kind == .folder { stack.append(full) }
                            }
                        }
                    }
                }
            }
        }
        sqlite3_finalize(ins)
        exec("COMMIT")
    }

    private func refresh(folder: String) {
        // Dropped events: re-index just that subtree.
        update(paths: [folder])
    }

    /// Names containing `query` (case-insensitive) under `scope`, at most `limit`.
    public func search(_ query: String, scope: String, limit: Int = 2000, isCancelled: () -> Bool = { false }) -> [String] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return [] }
        lock.lock(); defer { lock.unlock() }
        let lo = scope == "/" ? "/" : scope + "/"
        let hi = scope == "/" ? "0" : scope + "0"
        // Trigram MATCH needs 3+ characters; shorter queries scan the scope's path range.
        let useMatch = q.unicodeScalars.count >= 3
        let sql = useMatch
            ? "SELECT f.path FROM names JOIN files f ON f.id = names.rowid WHERE names.name MATCH ? AND f.path >= ? AND f.path < ? LIMIT ?"
            : "SELECT path FROM files WHERE name LIKE ? AND path >= ? AND path < ? LIMIT ?"
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(st) }
        let pattern = useMatch ? "\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : "%" + q + "%"
        sqlite3_bind_text(st, 1, pattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(st, 2, lo, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(st, 3, hi, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int(st, 4, Int32(limit))
        var out = [String]()
        while !isCancelled() && sqlite3_step(st) == SQLITE_ROW {
            out.append(String(cString: sqlite3_column_text(st, 0)))
        }
        return out
    }
}
