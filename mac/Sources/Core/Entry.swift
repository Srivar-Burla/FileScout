import Foundation

/// One item in a folder. Kept small and flat so a 100,000-item folder is a single
/// contiguous array that sorts and filters quickly.
public struct Entry {
    public enum Kind: UInt8 { case file, folder, link, other }

    public var name: String
    public var kind: Kind
    public var size: Int64          // bytes; -1 for folders (not computed)
    public var modified: Double     // seconds since 1970
    public var hidden: Bool
    /// Lower-cased UTF-8 bytes of `name`, computed once so sorting never touches String.
    public var key: [UInt8]

    public init(name: String, kind: Kind, size: Int64, modified: Double, hidden: Bool) {
        self.name = name
        self.kind = kind
        self.size = size
        self.modified = modified
        self.hidden = hidden
        self.key = Entry.foldKey(name)
    }

    public var isFolder: Bool { kind == .folder }

    public var fileExtension: String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        return String(name[name.index(after: dot)...]).lowercased()
    }

    static func foldKey(_ s: String) -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(s.utf8.count)
        for b in s.utf8 { out.append(b >= 65 && b <= 90 ? b | 0x20 : b) }
        return out
    }

    /// Reads one path with lstat. Used for single changes (FSEvents) and search results.
    public static func stat(path: String) -> Entry? {
        var st = Darwin.stat()
        guard lstat(path, &st) == 0 else { return nil }
        let name = (path as NSString).lastPathComponent
        let fmt = st.st_mode & S_IFMT
        let kind: Kind = fmt == S_IFDIR ? .folder : fmt == S_IFLNK ? .link : fmt == S_IFREG ? .file : .other
        let mtime = Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1e9
        let hidden = name.hasPrefix(".") || (st.st_flags & UInt32(UF_HIDDEN)) != 0
        return Entry(name: name, kind: kind, size: kind == .folder ? -1 : Int64(st.st_size),
                     modified: mtime, hidden: hidden)
    }
}

/// Finder-like "natural" order: case-insensitive, and runs of digits compare by value
/// (file2 before file10). Works on the precomputed byte keys.
@inline(__always)
public func naturalLess(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    return naturalCompare(a, b) < 0
}

public func naturalCompare(_ a: [UInt8], _ b: [UInt8]) -> Int {
    return a.withUnsafeBufferPointer { pa in
        b.withUnsafeBufferPointer { pb in
            var i = 0, j = 0
            let na = pa.count, nb = pb.count
            while i < na && j < nb {
                let ca = pa[i], cb = pb[j]
                let da = ca >= 48 && ca <= 57, db = cb >= 48 && cb <= 57
                if da && db {
                    // Skip leading zeros, then compare digit-run lengths, then digits.
                    var si = i; while si < na && pa[si] == 48 { si += 1 }
                    var sj = j; while sj < nb && pb[sj] == 48 { sj += 1 }
                    var ei = si; while ei < na && pa[ei] >= 48 && pa[ei] <= 57 { ei += 1 }
                    var ej = sj; while ej < nb && pb[ej] >= 48 && pb[ej] <= 57 { ej += 1 }
                    let la = ei - si, lb = ej - sj
                    if la != lb { return la < lb ? -1 : 1 }
                    var k = 0
                    while k < la {
                        if pa[si + k] != pb[sj + k] { return pa[si + k] < pb[sj + k] ? -1 : 1 }
                        k += 1
                    }
                    i = ei; j = ej
                    continue
                }
                if ca != cb { return ca < cb ? -1 : 1 }
                i += 1; j += 1
            }
            if na - i != nb - j { return (na - i) < (nb - j) ? -1 : 1 }
            return 0
        }
    }
}

public enum SortField: String { case name, modified, size, kind }

public struct SortOrder: Equatable {
    public var field: SortField
    public var ascending: Bool
    public var foldersFirst: Bool
    public init(field: SortField = .name, ascending: Bool = true, foldersFirst: Bool = true) {
        self.field = field; self.ascending = ascending; self.foldersFirst = foldersFirst
    }

    /// Strict weak ordering used everywhere (full sorts and single inserts).
    public func less(_ x: Entry, _ y: Entry) -> Bool {
        if foldersFirst && x.isFolder != y.isFolder { return x.isFolder }
        var c: Int
        switch field {
        case .name: c = 0
        case .modified: c = x.modified < y.modified ? -1 : (x.modified > y.modified ? 1 : 0)
        case .size: c = x.size < y.size ? -1 : (x.size > y.size ? 1 : 0)
        case .kind:
            let ex = x.fileExtension, ey = y.fileExtension
            c = ex < ey ? -1 : (ex > ey ? 1 : 0)
        }
        if c == 0 { c = naturalCompare(x.key, y.key) }
        return ascending ? c < 0 : c > 0
    }

    public func sort(_ entries: inout [Entry]) {
        if field != .kind { entries.sort(by: less); return }
        // Kind compares extensions; compute each once instead of once per comparison.
        let exts = entries.map { Entry.foldKey($0.fileExtension) }
        var idx = Array(entries.indices)
        idx.sort { a, b in
            let x = entries[a], y = entries[b]
            if foldersFirst && x.isFolder != y.isFolder { return x.isFolder }
            var c = naturalCompare(exts[a], exts[b])
            if c == 0 { c = naturalCompare(x.key, y.key) }
            return ascending ? c < 0 : c > 0
        }
        entries = idx.map { entries[$0] }
    }

    /// Index where `e` belongs in an array already sorted by this order.
    public func insertionIndex(of e: Entry, in entries: [Entry]) -> Int {
        var lo = 0, hi = entries.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if less(entries[mid], e) { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}
