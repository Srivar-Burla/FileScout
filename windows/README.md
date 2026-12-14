# File Scout for Windows (planned)

Not built yet. The Mac prototype keeps folder reading, watching and search in
`mac/Sources/Core`, behind a small surface, so a Windows version can supply the same
pieces with Windows' own fast paths:

| Mac (prototype) | Windows equivalent |
|---|---|
| `getattrlistbulk` batched reads | `NtQueryDirectoryFile` / `FindFirstFileEx` with `FIND_FIRST_EX_LARGE_FETCH` and `FindExInfoBasic` |
| FSEvents | `ReadDirectoryChangesW` (per folder) and the NTFS USN change journal (index) |
| Spotlight | Windows Search (`SystemIndex` via OLE DB) |
| SQLite filename index | Same SQLite schema, seeded by reading the NTFS Master File Table, as Everything does |
| AppKit virtual table/outline | WinForms `ListView` in virtual mode + `TreeView` (C#, like SnapNote) |

Language: C# like SnapNote, unless the index engine is worth sharing, in which case
a Rust core for the index could be considered.
