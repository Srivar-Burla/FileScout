# Treeline for Mac

## Install

1. Put this `mac` folder where you want Treeline to live, for example `~/Applications/Treeline`.
2. Double-click **Set up Treeline.command**. It builds `Treeline.app` and `treeline-bench` with
   Apple's free Command Line Tools (it offers to install them if needed) and opens Treeline.
3. The first time you open Desktop, Documents or Downloads, macOS asks whether Treeline may
   read that folder. Allow it.

The app is signed for this Mac only (ad-hoc), so there is no Apple Developer ID involved.

## Use

- Left: folder tree. Expand a folder to load its subfolders. Click to open it.
- Right: the folder's items. Click a column header to sort.
- Return or double-click opens; Backspace or Command-Up goes to the enclosing folder.
- Command-[ and Command-] go back and forward. Shift-Command-H goes home.
- Command-F searches the current folder and everything inside it. Esc clears the search.
- Shift-Command-. shows hidden files.
- The status bar shows how long the folder took: first rows, then all items.

The first search in a folder also builds a filename index for it in the background
(stored in `~/Library/Application Support/Treeline/names.sqlite`), so later searches
also find files Spotlight skips, such as those in hidden folders.

## Speed check

```
./treeline-bench --app Treeline.app
```

The first run creates test folders in `~/Library/Caches/Treeline` (about a minute).
Add `--files 250000` to try a bigger folder.

## Code

| File | Role |
|---|---|
| `Sources/Core/DirReader.swift` | Batched folder reading with `getattrlistbulk`, fallback to `readdir` |
| `Sources/Core/Entry.swift` | Compact item record, natural sort, sort orders |
| `Sources/Core/FolderModel.swift` | Streams a folder in, sorts off the main thread, applies FSEvents changes |
| `Sources/Core/FolderWatcher.swift` | FSEvents wrapper reporting changed paths |
| `Sources/Core/NameIndex.swift` | SQLite FTS5 trigram filename index |
| `Sources/Core/Search.swift` | Spotlight + index search, streamed and cancellable |
| `Sources/App/*.swift` | AppKit window: tree, list, top bar, status bar (Linework look) |
| `Sources/Bench/main.swift` | `treeline-bench` |

`Sources/Core` has no AppKit in it. A Windows version can provide the same pieces with
Windows APIs (see `../windows/README.md`).

## If something goes wrong

- **"The build failed"**: send the messages shown to Claude. Run with
  `TREELINE_VERBOSE=1 ./Set\ up\ Treeline.command` for the full log.
- **A folder shows "Treeline isn't allowed to read this folder"**: open System Settings,
  Privacy & Security, Files and Folders (or Full Disk Access), and allow Treeline.
