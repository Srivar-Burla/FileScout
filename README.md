# File Scout

A Mac file explorer that's nicer to use than Finder. Everything answers you: the folder
tree, the list and the path bar always show the same place, hovering previews where a
click will take you, and copying a path or pasting one to jump there is one key away.
Open source (MIT), no paid services.

Version **0.9.0** for macOS 13 and later. **Mac only for now.** Not there yet: tabs, a column
or icon view, tags, and a Windows version (the [windows/](windows/) folder holds the plan).

## Why it feels better

| In Finder | In File Scout |
|---|---|
| The sidebar, the window and the path don't always agree | Tree, list and path bar move together: pick a folder anywhere and the other two follow. A self-check walks every way of moving around on each build. |
| Hovering does nothing | Hovering a folder in either panel outlines it in the other and previews it in the path bar; folder lids lift as the pointer passes. Optional soft sounds and Force Touch haptics. |
| Paths are awkward to copy or reach | ⌥⌘C copies a path; paste a path (⌘V or ⌘L) and File Scout goes there, file selected. |
| The start page is a folder | Home: Quick access tiles, recent files, favorites (⌘D), and drives with free space, iCloud Drive and Google Drive included. |
| Going back loses the trail | Hold Back for the whole history as a stack of cards; pick any step. |
| Shortcuts are hidden | Every top-bar icon shows what it does and its shortcut; a built-in guide (⌘/) lists the rest. |
| Right-click menus differ by place | The same full menu in the list, the tree and on Home: Open With, Quick Look, Get Info, Compress, Make Alias, Share, Open in Terminal, Eject. |
| Other apps always open Finder | SnapNote, DeckDrop, Clearflow and Sutreum show and pick files in File Scout when it's installed (switch in Settings; [how it works](INTEGRATION.md)). |
| Every update asks for folder access again | A free local signing certificate keeps permissions across updates; a Home card leads you to Full Disk Access once. |

It also does the everyday work: copy, cut and paste files, drag and drop with spring-loaded
folders, New Folder, Rename, Duplicate, Move to Trash with Put Back, rectangle selection.

| Folder | What's there |
|---|---|
| [mac/](mac/) | Native Swift + AppKit app, the speed benchmark, and the one-time setup script |
| [windows/](windows/) | Notes for a later Windows version |

## And it stays fast

Speed is the floor, not the pitch: very large folders and searches stay instant.

| Complaint about other browsers | What File Scout does |
|---|---|
| Large folders take seconds to open | Reads folders with `getattrlistbulk`, one system call for thousands of items (name, type, date, size), on a background queue. The first batch uses a small buffer so rows appear almost at once; the rest stream in. |
| Scrolling stutters | AppKit's table and outline views only create views for the rows on screen. Icons are cached per file type and fetched when a row is drawn. |
| Re-sorting freezes the window | Sorting runs off the main thread on precomputed byte keys (natural order: file2 before file10). |
| Changes trigger a full rescan | FSEvents reports the exact paths that changed; File Scout stats just those and inserts, updates or removes them in place. |
| Search is slow | Spotlight (`NSMetadataQuery`) answers first from its existing index. A small SQLite FTS5 trigram filename index covers places Spotlight skips, kept current by FSEvents. Results stream in, and every keystroke cancels the previous search. |

## Speed budget

`filescout-bench` checks these on every build (median of 5 runs, 100,000-item folder):

| Check | Budget |
|---|---|
| First rows ready | 100 ms |
| First rows drawn in the real window (`--app`) | 100 ms |
| Read all 100,000 items | 600 ms |
| Sort 100,000 by name | 250 ms |
| Sort 100,000 by date | 150 ms |
| Name search in the index (100,000 names) | 50 ms |

It exits with code 1 if any check fails.
