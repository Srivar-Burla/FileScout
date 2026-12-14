# File Scout: Product Context

## Origin

The file browsers I use are fine on small folders and get slow exactly where I need them: a folder with tens of thousands of items takes seconds to open, scrolling stutters, re-sorting freezes the window, a change on disk triggers a full rescan, and search waits on an index that does not cover everything. File Scout is a prototype to find out how fast a plain, single-pane browser with a folder tree can be if speed is the first requirement instead of an afterthought.

## The user and the job

The user is someone who lives in large folders (downloads, project trees, photo dumps, build output) and wants to open, sort and search them without waiting. The job is "show me what's in this folder, now, and find that file, now." It is deliberately not a Finder replacement with tabs, previews and tags. It is one window with a tree on the left and a list on the right.

## Product decisions and tradeoffs

**Speed is defined as numbers, and the build checks them.** Rather than "feels fast", the prototype ships with `filescout-bench`, which builds a 100,000-item test folder and checks a budget on every build, using the median of five runs: first rows ready in 100 ms, first rows drawn in the real window in 100 ms, all 100,000 items read in 600 ms, sort by name in 250 ms, sort by date in 150 ms, and a name search in the index in 50 ms. It exits with code 1 if any check fails, so a regression is a failed build, not a vague impression.

**Each common complaint maps to one specific technique.**

| Complaint | What File Scout does |
|---|---|
| Large folders open slowly | `getattrlistbulk` reads name, type, date and size for thousands of items per system call on a background queue. The first batch uses a small buffer so rows appear almost at once, then the rest stream in. Falls back to `readdir` where needed. |
| Scrolling stutters | AppKit table and outline views only create views for visible rows. Icons are cached per file type and fetched when a row is drawn. |
| Sorting freezes the window | Sorting runs off the main thread on precomputed byte keys, with natural order (file2 before file10). |
| Changes cause a full rescan | FSEvents reports the exact paths that changed; only those are stat'ed and inserted, updated or removed in place. |
| Search is slow or incomplete | Spotlight (`NSMetadataQuery`) answers first from its existing index, and a small SQLite FTS5 trigram filename index covers places Spotlight skips, such as hidden folders. Results stream in and each keystroke cancels the previous search. |

**Native Swift and AppKit, built on the user's Mac.** No Electron and no web view, because the whole point is the platform's own fast paths. The setup script builds the app and the benchmark with Apple's free Command Line Tools and ad-hoc signs them for that Mac, so there is no Apple Developer ID and nothing else is downloaded. The script also tries older installed SDKs if the default one is newer than the compiler, a mismatch that shows up on some Command Line Tools installs.

**Core logic kept free of AppKit.** Folder reading, watching, the filename index and search live in `Sources/Core` with no UI imports, behind a small surface. That is what makes a Windows version a matter of swapping in Windows' own fast paths (`FindFirstFileEx` with large fetch, `ReadDirectoryChangesW` and the USN journal, Windows Search, an MFT-seeded index) rather than a rewrite. The Windows plan is written down but not built.

**Open source, no paid services.** MIT licensed. The filename index is a local SQLite file in Application Support.

### Rejected or deferred

A cross-platform UI toolkit was not used, since it would sit between the app and the exact APIs that make it fast. A Windows build was deferred until the Mac prototype proves the approach. Previews, tabs and file operations beyond opening are out of scope for 0.1.

## Build plan

- [x] Batched folder reading with streaming first rows
- [x] Folder tree and sortable list with natural ordering
- [x] In-place updates from FSEvents
- [x] Spotlight plus SQLite FTS5 trigram filename search, streamed and cancellable
- [x] Speed benchmark with budgets that fail the build
- [x] One-step setup script with SDK fallback and ad-hoc signing
- [x] Renamed from Treeline to File Scout
- [ ] Publish benchmark results from a real Mac run
- [ ] Windows version on the same Core design

## What this demonstrates

Turning a vague quality ("fast") into measurable budgets and a check that enforces them, then tracing each user complaint to a specific engineering choice. Keeping scope narrow on purpose for a prototype, and structuring the code so the second platform is a planned port rather than a rewrite.
