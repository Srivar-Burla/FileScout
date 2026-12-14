# File Scout Build Log

A chronological record of decisions and observations while building File Scout. Newest entries at the bottom.

These entries were reconstructed on 14 December 2026 from the repository's commit history and code. The prototype was built in a single cloud session that is not readable from the machine this log was written on, so the log is short and sticks to what the commits and code show.

---

## Entry 1: Treeline 0.1, the first prototype (14 December 2026)

**Started from the complaints, not from a feature list.** The first commit, then called Treeline, is a native Swift and AppKit Mac app with a folder tree, a sortable list, search, and a speed benchmark, about 2,200 lines in 19 files. The README frames every design choice against a specific complaint about existing browsers: large folders opening slowly, stuttering scroll, sorting that freezes the window, full rescans on every change, and slow or incomplete search. Each complaint gets one technique: `getattrlistbulk` batched reads with a small first buffer so rows appear immediately, AppKit's virtual table and outline views, off-main-thread sorting on precomputed natural-order keys, FSEvents for in-place updates, and Spotlight plus a SQLite FTS5 trigram filename index for search.

**The benchmark was part of the first commit, not added later.** `filescout-bench` creates a 100,000-item folder in the caches directory and checks six budgets (first rows ready and first rows drawn in the real window at 100 ms each, all items read in 600 ms, name sort in 250 ms, date sort in 150 ms, index search in 50 ms) as the median of five runs, and exits non-zero if any are missed. Putting the definition of "fast" into the first commit means every later change has to keep passing it.

**Core logic was separated from the UI from the start.** Everything that touches the file system (reading, watching, indexing, searching) sits in `Sources/Core` with no AppKit, and the benchmark links only against Core. The `windows/` folder holds a written plan that maps each Mac piece to its Windows counterpart (`FindFirstFileEx` with large fetch, `ReadDirectoryChangesW` and the USN journal, Windows Search, an index seeded from the NTFS Master File Table, a virtual WinForms ListView in C# like SnapNote) without building it yet.

**Setup builds on the user's Mac with Apple's own tools.** `Set up File Scout.command` compiles the app and the benchmark with the Command Line Tools, offers to install them if missing, ad-hoc signs the result, and, if the default SDK is newer than the compiler, retries with older installed SDKs. That last fallback is the same problem SnapNote's Mac setup ran into, carried over rather than rediscovered.

## Entry 2: A compile fix in the batched reader (14 December 2026)

**`loadUnaligned` takes the byte offset before the type, and the first version had them the other way round.** Ten minutes after the first commit, two calls in `DirReader.swift` were corrected from `loadUnaligned(as:fromByteOffset:)` to `loadUnaligned(fromByteOffset:as:)`, for the name length and the nanoseconds field of the modification date. Swift's argument labels are order-sensitive, so this is a build error rather than a silent bug, but it sits in the one function the whole speed story depends on, which parses the packed attribute buffers that `getattrlistbulk` returns.

## Entry 3: Renamed to File Scout (14 December 2026)

**Treeline became File Scout across the app, the benchmark and the docs.** The rename touched 13 files in one commit, with a follow-up catching the remaining mentions. The benchmark binary became `filescout-bench`, the index moved to `~/Library/Application Support/File Scout/`, and the bench examples were updated to quote the app path, since "File Scout.app" now has a space in it.

**What is still open.** The README states the budgets but no measured results from a real Mac run are recorded in the repo yet, and the Windows version is a plan only.
