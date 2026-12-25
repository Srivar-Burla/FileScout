# File Scout for Mac

## Install

1. Put this `mac` folder where you want File Scout to live, for example `~/Applications/File Scout`.
2. Double-click **Set up File Scout.command**. It builds `File Scout.app` and `filescout-bench` with
   Apple's free Command Line Tools (it offers to install them if needed) and opens File Scout.
3. File Scout opens on Home with a card asking for **Full Disk Access**. macOS doesn't let apps
   ask for this with a pop-up, so the card's **Open Settings** button takes you to
   System Settings > Privacy & Security > Full Disk Access: switch File Scout on. The card
   notices when it's on and goes away. (Choose "Not now" to skip; macOS then asks folder by
   folder, and the Help menu keeps an "Open Full Disk Access Settings" item.)

Setup makes a free "File Scout Local Signing" certificate the first time (in its own keychain
under ~/Library/Application Support/File Scout/signing, no prompts, nothing uploaded) and signs
every build with it. macOS remembers permissions by signature, so access you grant once
survives updates. No Apple Developer ID is involved. Set `FILESCOUT_ADHOC=1` to sign ad-hoc
instead (then macOS asks again after each update).

## Use

- Left: folder tree. Expand a folder to load its subfolders. Click to open it.
- Right: the folder's items. Click a column header to sort.
- Return or double-click opens; Backspace or Command-Up goes to the enclosing folder.
- Command-[ and Command-] go back and forward. Shift-Command-H goes home.
- Command-F searches the current folder and everything inside it. Esc clears the search.
- Shift-Command-. shows hidden files.
- The status bar shows how long the folder took: first rows, then all items.

The first search in a folder also builds a filename index for it in the background
(stored in `~/Library/Application Support/File Scout/names.sqlite`), so later searches
also find files Spotlight skips, such as those in hidden folders.

## Updates

File Scout updates itself from this repository's GitHub Releases. It looks shortly after it opens and then every few hours, tells you when a new version is out (a note in the corner and a card on Home), and **Update now** rebuilds it in place with the same signature, so folder access and Full Disk Access stay. **File Scout > Check for Updates…** checks right away; the **Updates** switch in the settings popover turns the automatic check off. Publishing a release: [RELEASING.md](../RELEASING.md).

## Look

File Scout uses the Linework design system shared by all the tools: Linework's colour
tokens in light and dark, Hanken Grotesk and JetBrains Mono (bundled), 16px line icons
with a 1.25px stroke, ghost buttons, the Linework input, sunken table header and quiet
sunken selection, a 2px focus ring in the focus colour, and Linework empty states.
`Sources/App/Theme.swift` holds the tokens and `Sources/App/Controls.swift` the controls.

## Speed check

```
./filescout-bench --app "File Scout.app"
```

The first run creates test folders in `~/Library/Caches/FileScout` (about a minute).
Add `--files 250000` to try a bigger folder.

## Code

| File | Role |
|---|---|
| `Sources/Core/DirReader.swift` | Batched folder reading with `getattrlistbulk`, fallback to `readdir` |
| `Sources/Core/Entry.swift` | Compact item record, natural sort, sort orders |
| `Sources/Core/FolderModel.swift` | Streams a folder in, sorts off the main thread, applies FSEvents changes |
| `Sources/Core/FolderWatcher.swift` | FSEvents wrapper reporting changed paths |
| `Sources/Core/NameIndex.swift` | SQLite FTS5 trigram filename index |
| `Sources/Core/PathText.swift` | Reads pasted or typed text as a path: `~`, quotes, Terminal escapes, `file://` |
| `Sources/Core/Search.swift` | Spotlight + index search, streamed and cancellable |
| `Sources/App/*.swift` | AppKit window: tree, list, top bar, status bar (Linework look) |
| `Sources/Bench/main.swift` | `filescout-bench` |

`Sources/Core` has no AppKit in it. A Windows version can provide the same pieces with
Windows APIs (see `../windows/README.md`).

## If something goes wrong

- **"The build failed"**: send the messages shown to Claude. Run with
  `FILESCOUT_VERBOSE=1 ./Set\ up\ File\ Scout.command` for the full log.
- **A folder shows "File Scout isn't allowed to read this folder"**: open System Settings,
  Privacy & Security, Files and Folders (or Full Disk Access), and allow File Scout.
