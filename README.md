# File Scout

A fast, single-pane file browser with a folder tree, built to stay quick in very large
folders and when searching. Open source (MIT), no paid services.

Status: **prototype 0.1** (Mac). The Windows folder holds the plan for a port.

| Folder | What's there |
|---|---|
| [mac/](mac/) | Native Swift + AppKit app, the speed benchmark, and the one-time setup script |
| [windows/](windows/) | Notes for a later Windows version |

## Why it's fast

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
