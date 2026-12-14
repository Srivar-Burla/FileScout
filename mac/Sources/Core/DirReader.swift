import Foundation

public struct ReadError: Error, CustomStringConvertible {
    public let path: String
    public let code: Int32
    public var description: String {
        switch code {
        case EACCES, EPERM: return "File Scout isn't allowed to read this folder. Allow it in System Settings, Privacy & Security, Files and Folders."
        case ENOENT: return "This folder no longer exists."
        default: return String(cString: strerror(code))
        }
    }
}

/// Reads a folder's items in batches with getattrlistbulk(2): one system call returns
/// the name, type, date, flags and size of thousands of items at once, so there is no
/// per-file stat. The first batch uses a small buffer so the first rows reach the
/// screen as early as possible; later batches use a large one for throughput.
public enum DirReader {
    // Attribute bits (sys/attr.h), spelled out as UInt32 to avoid macro import quirks.
    static let CMN_NAME: UInt32 = 0x0000_0001
    static let CMN_OBJTYPE: UInt32 = 0x0000_0008
    static let CMN_MODTIME: UInt32 = 0x0000_0400
    static let CMN_FLAGS: UInt32 = 0x0004_0000
    static let CMN_ERROR: UInt32 = 0x2000_0000
    static let CMN_RETURNED_ATTRS: UInt32 = 0x8000_0000
    static let FILE_DATALENGTH: UInt32 = 0x0000_0200
    static let PACK_INVAL_ATTRS: UInt64 = 0x0000_0008

    public static var firstBufferSize = 16 * 1024
    public static var bufferSize = 512 * 1024

    /// Reads `path` synchronously (call it off the main thread). `onBatch` receives
    /// each batch as it is decoded. Returns the total number of items delivered.
    @discardableResult
    public static func read(path: String,
                            foldersOnly: Bool = false,
                            includeHidden: Bool = true,
                            isCancelled: () -> Bool = { false },
                            onBatch: ([Entry]) -> Void) throws -> Int {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw ReadError(path: path, code: errno) }
        defer { close(fd) }

        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.commonattr = CMN_RETURNED_ATTRS | CMN_NAME | CMN_ERROR | CMN_OBJTYPE | CMN_MODTIME | CMN_FLAGS
        al.fileattr = FILE_DATALENGTH

        var total = 0
        var size = firstBufferSize
        let buf = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
        defer { buf.deallocate() }

        while !isCancelled() {
            let n = withUnsafeMutablePointer(to: &al) { alp in
                getattrlistbulk(fd, alp, buf, size, PACK_INVAL_ATTRS)
            }
            if n < 0 {
                let err = errno
                if total == 0 && (err == ENOTSUP || err == EINVAL) {
                    // File system without bulk support (some network/FUSE volumes).
                    return try readFallback(path: path, foldersOnly: foldersOnly,
                                            includeHidden: includeHidden, isCancelled: isCancelled, onBatch: onBatch)
                }
                throw ReadError(path: path, code: err)
            }
            if n == 0 { break }

            var batch = [Entry]()
            batch.reserveCapacity(Int(n))
            var p = UnsafeRawPointer(buf)
            for _ in 0..<n {
                let length = Int(p.loadUnaligned(as: UInt32.self))
                defer { p += length }
                var q = p + 4
                // attribute_set_t: common, vol, dir, file, fork
                q += 20
                let err = q.loadUnaligned(as: UInt32.self); q += 4
                if err != 0 { continue }
                let nameRef = q
                let nameOff = Int(q.loadUnaligned(as: Int32.self))
                let nameLen = Int(q.loadUnaligned(fromByteOffset: 4, as: UInt32.self)); q += 8
                let objType = q.loadUnaligned(as: UInt32.self); q += 4
                let sec = q.loadUnaligned(as: Int.self)
                let nsec = q.loadUnaligned(fromByteOffset: 8, as: Int.self); q += 16
                let flags = q.loadUnaligned(as: UInt32.self); q += 4
                let dataLen = q.loadUnaligned(as: Int64.self)

                let kind: Entry.Kind
                switch objType {
                case 1: kind = .file
                case 2: kind = .folder
                case 5: kind = .link
                default: kind = .other
                }
                if foldersOnly && kind != .folder { continue }

                let namePtr = (nameRef + nameOff).assumingMemoryBound(to: UInt8.self)
                let name = String(decoding: UnsafeBufferPointer(start: namePtr, count: max(0, nameLen - 1)), as: UTF8.self)
                let hidden = name.first == "." || (flags & UInt32(UF_HIDDEN)) != 0
                if !includeHidden && hidden { continue }

                batch.append(Entry(name: name, kind: kind,
                                   size: kind == .folder ? -1 : dataLen,
                                   modified: Double(sec) + Double(nsec) / 1e9,
                                   hidden: hidden))
            }
            total += batch.count
            if !batch.isEmpty { onBatch(batch) }
            size = bufferSize
        }
        return total
    }

    static func readFallback(path: String, foldersOnly: Bool, includeHidden: Bool,
                             isCancelled: () -> Bool, onBatch: ([Entry]) -> Void) throws -> Int {
        guard let dir = opendir(path) else { throw ReadError(path: path, code: errno) }
        defer { closedir(dir) }
        var batch = [Entry]()
        var total = 0
        let base = path.hasSuffix("/") ? path : path + "/"
        while !isCancelled(), let ent = readdir(dir) {
            let name = withUnsafeBytes(of: ent.pointee.d_name) { raw -> String in
                let p = raw.bindMemory(to: CChar.self)
                return String(cString: p.baseAddress!)
            }
            if name == "." || name == ".." { continue }
            guard let e = Entry.stat(path: base + name) else { continue }
            if foldersOnly && e.kind != .folder { continue }
            if !includeHidden && e.hidden { continue }
            batch.append(e)
            if batch.count >= 2000 { total += batch.count; onBatch(batch); batch.removeAll(keepingCapacity: true) }
        }
        if !batch.isEmpty { total += batch.count; onBatch(batch) }
        return total
    }
}
