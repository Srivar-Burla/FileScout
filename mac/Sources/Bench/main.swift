import Foundation

// filescout-bench: checks File Scout's speed budget on this Mac.
//
//   filescout-bench                     run everything with defaults
//   filescout-bench --files 100000      size of the big flat folder
//   filescout-bench --app "File Scout.app"  also time first rows drawn in the real window
//
// Exit code 0 when every budget passes, 1 otherwise.

struct Budget { let name: String; let limitMs: Double; var resultMs: Double = 0; var note = "" }

var args = Array(CommandLine.arguments.dropFirst())
func opt(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
let fileCount = Int(opt("--files") ?? "") ?? 100_000
let treeFolders = 1_000, treeFilesPerFolder = 100
let runs = 5
let appPath = opt("--app")
let caches = (NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first ?? NSTemporaryDirectory()) + "/FileScout"
let flatDir = opt("--dir") ?? "\(caches)/bench-flat-\(fileCount)"
let treeDir = "\(caches)/bench-tree"

func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func ms(since t: UInt64) -> Double { Double(now() - t) / 1e6 }
func median(_ xs: [Double]) -> Double { let s = xs.sorted(); return s[s.count / 2] }
let exts = ["txt", "jpg", "pdf", "swift", "md", "png", "zip", "json"]

func touch(_ path: String) {
    let fd = open(path, O_CREAT | O_WRONLY, 0o644)
    if fd >= 0 { close(fd) }
}

func prepareFlat() {
    let done = flatDir + "/.filescout-bench-ready"
    if FileManager.default.fileExists(atPath: done) { return }
    print("Creating \(fileCount) files in \(flatDir) (one time, about a minute) ...")
    try? FileManager.default.removeItem(atPath: flatDir)
    try? FileManager.default.createDirectory(atPath: flatDir, withIntermediateDirectories: true)
    for i in 0..<fileCount {
        if i % 500 == 0 {
            try? FileManager.default.createDirectory(atPath: flatDir + "/Folder \(i / 500)", withIntermediateDirectories: false)
        }
        touch(flatDir + "/file \(i) report.\(exts[i % exts.count])")
    }
    touch(done)
}

func prepareTree() {
    let done = treeDir + "/.filescout-bench-ready"
    if FileManager.default.fileExists(atPath: done) { return }
    print("Creating a \(treeFolders * treeFilesPerFolder)-file tree in \(treeDir) (one time) ...")
    try? FileManager.default.removeItem(atPath: treeDir)
    for f in 0..<treeFolders {
        let dir = "\(treeDir)/area \(f / 100)/project \(f)"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for i in 0..<treeFilesPerFolder {
            touch("\(dir)/note-\(f)-\(i).\(exts[i % exts.count])")
        }
    }
    touch(done)
}

prepareFlat()
prepareTree()

var budgets: [Budget] = []
print("")
print("File Scout speed budget, \(runs) runs each, median shown")
print("Folder: \(flatDir)")
print("")

// 1. First rows: open the folder, decode the first batch, sort it.
var firstRows: [Double] = [], firstCount = 0
// 2. All items read.
var fullRead: [Double] = [], total = 0
for _ in 0..<runs {
    let rt = now()
    var first = true
    var items = [Entry]()
    total = try! DirReader.read(path: flatDir) { batch in
        if first {
            var b = batch
            SortOrder().sort(&b)
            firstRows.append(ms(since: rt))
            firstCount = b.count
            first = false
        }
        items.append(contentsOf: batch)
    }
    fullRead.append(ms(since: rt))
}
budgets.append(Budget(name: "First rows ready (\(firstCount) rows)", limitMs: 100, resultMs: median(firstRows)))
budgets.append(Budget(name: "Read all \(total) items", limitMs: 600, resultMs: median(fullRead)))

// 3. Sorting everything, by name and by date.
var all = [Entry]()
_ = try! DirReader.read(path: flatDir) { all.append(contentsOf: $0) }
var sortName: [Double] = [], sortDate: [Double] = []
for _ in 0..<runs {
    var a = all.shuffled()
    var st = now(); SortOrder(field: .name).sort(&a); sortName.append(ms(since: st))
    a.shuffle()
    st = now(); SortOrder(field: .modified, ascending: false).sort(&a); sortDate.append(ms(since: st))
}
budgets.append(Budget(name: "Sort \(all.count) by name", limitMs: 250, resultMs: median(sortName)))
budgets.append(Budget(name: "Sort \(all.count) by date", limitMs: 150, resultMs: median(sortDate)))

// Baseline for comparison only: the usual FileManager way.
var baseline: [Double] = []
for _ in 0..<3 {
    let bt = now()
    let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
    let urls = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: flatDir), includingPropertiesForKeys: keys)) ?? []
    var n = 0
    for u in urls { if let v = try? u.resourceValues(forKeys: Set(keys)), v.isDirectory == true { n += 1 } }
    baseline.append(ms(since: bt))
}

// 4. Filename index: build once, then query.
let dbPath = "\(caches)/bench-index.sqlite"
for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dbPath + suffix) }
let index = try! NameIndex(file: dbPath)
var t: UInt64 = now()
let indexed = index.build(root: treeDir)
let buildMs = ms(since: t)
budgets.append(Budget(name: "Index \(indexed) names", limitMs: 15_000, resultMs: buildMs))
var queries: [Double] = []
var hitCount = 0
for q in ["note-512-4", "742-9", "project 9", ".md", "zz-none"] {
    for _ in 0..<runs {
        t = now()
        hitCount = index.search(q, scope: treeDir).count
        queries.append(ms(since: t))
    }
}
budgets.append(Budget(name: "Name search (index, 5 queries)", limitMs: 50, resultMs: median(queries)))
var short: [Double] = []
for _ in 0..<runs { t = now(); _ = index.search("7", scope: treeDir, limit: 2000); short.append(ms(since: t)) }
budgets.append(Budget(name: "One-letter search (index)", limitMs: 50, resultMs: median(short)))

// 5. Real window: time until the first rows are drawn.
if let app = appPath {
    let exe = app.hasSuffix(".app") ? app + "/Contents/MacOS/FileScout" : app
    var drawn: [Double] = []
    for _ in 0..<3 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["--measure", flatDir]
        let pipe = Pipe()
        p.standardOutput = pipe
        try? p.run()
        p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        for line in out.split(separator: "\n") where line.hasPrefix("first-rows-drawn-ms=") {
            let v = line.dropFirst("first-rows-drawn-ms=".count).split(separator: " ").first.flatMap { Double($0) }
            if let v = v { drawn.append(v) }
        }
    }
    if drawn.isEmpty {
        budgets.append(Budget(name: "First rows drawn in the window", limitMs: 100, resultMs: .infinity, note: "app gave no timing"))
    } else {
        budgets.append(Budget(name: "First rows drawn in the window", limitMs: 100, resultMs: median(drawn)))
    }
}

// Report
func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s : s + String(repeating: " ", count: n - s.count) }
func lpad(_ s: String, _ n: Int) -> String { s.count >= n ? s : String(repeating: " ", count: n - s.count) + s }
var failed = 0
print(pad("Check", 40) + lpad("Result", 12) + lpad("Budget", 12) + "  ")
print(String(repeating: "-", count: 72))
for b in budgets {
    let ok = b.resultMs <= b.limitMs
    if !ok { failed += 1 }
    print(pad(b.name, 40) + lpad(String(format: "%.1f ms", b.resultMs), 12) + lpad(String(format: "%.0f ms", b.limitMs), 12)
          + "  " + (ok ? "pass" : "FAIL") + (b.note.isEmpty ? "" : "  (\(b.note))"))
}
print(String(repeating: "-", count: 72))
print(String(format: "For comparison, FileManager reading the same folder: %.0f ms", median(baseline)))
print(failed == 0 ? "All \(budgets.count) checks passed." : "\(failed) of \(budgets.count) checks failed.")
exit(failed == 0 ? 0 : 1)
