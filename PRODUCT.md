# File Scout: Product Context

## Origin

File Scout started from a look at what people say about the file browsers they use. The loudest complaints were about speed: big folders taking seconds to open, sorting that froze the window, search that missed things. My question was "How would approach Building it If we wanted to avoid the speed complaints that we saw in the User sentiment section". The first prototype, then called Treeline, answered that within the hour and passed every speed check on my Mac.

Using it changed what I asked for. Almost nothing after that first build was about speed. It was about how the browser feels: that it didn't follow the design system I use for my tools, that Cmd+C, Cmd+X and Cmd+V didn't work on files, that there was no path bar or back button, that the tree and the list felt "as though the 2 are independent", that hovering did nothing, that every update asked for folder access again. Speed turned out to matter to a few people a few times a day, while how the browser feels matters to everyone all day. So File Scout's pitch became **a file explorer that is nicer to use than Finder**, and it keeps the speed work as its floor.

## The user and the job

The user is anyone who moves around their files all day: projects, downloads, documents, cloud drives. The job is "take me to the thing, show me where I am, and let me act on it without thinking." File Scout is a full everyday explorer, not a narrow tool. It is one window with a tree, a list and a path bar that always agree, a Home page to start from, and the file operations people expect.

## Product decisions and tradeoffs

**Every part of the window answers the person.** The folder tree, the list and the path bar always show the same place. Pick a folder in any of them and the other two follow. Hovering a folder in either panel outlines it in the other and previews it in the path bar, and folder lids lift as the pointer passes. Feedback is optional and quiet: soft sounds synthesised in code (off by default, so it stays quiet like most Mac apps) and Force Touch haptics (on). A self-check (`FileScout --sync-check`) walks every way of moving around (tree clicks, list opens, typed and pasted paths, links, back, forward, up, Home, Trash, new folders) and fails if the three disagree, the selection isn't drawn, or the hover handlers aren't wired up.

**Paths are first-class.** I asked to "Copy and Paste File paths directly" and for pasting to take me there. ⌥⌘C copies a path. Pasting a path with ⌘V or ⌘L goes there and selects the file. The path bar shows where you are and previews where a click will take you.

**A Home page instead of a folder.** File Scout opens on Home, modelled on Windows 11 Explorer's: Quick access tiles, drives with free space (placed above recents and favorites), cloud drives (iCloud Drive and anything synced into `~/Library/CloudStorage`, such as Google Drive, found without signing in), and recent files and favorites (⌘D).

**Discoverable by design.** Every top-bar icon shows a tip with its name, its shortcut and one line on what it does. A built-in guide (⌘/) lists the rest, and a Settings button in the top bar holds the Sounds and Haptics switches, because I couldn't find them in the macOS menu bar. The same full right-click menu, modelled on what Finder and Windows Explorer offer, appears in the list, the tree and on Home: Open With, Quick Look, Get Info, Compress, Make Alias, New Folder with Selection, Share, Open in Terminal and Eject. Holding Back shows the whole history as a stack of cards.

**Permissions asked once, kept across updates.** macOS ties privacy permissions to an app's signature. An ad-hoc signature changes with every build, so each update looked like a new app and asked for folder access again. Setup now makes a free, local "File Scout Local Signing" certificate in its own keychain. It needs no Apple Developer ID and no prompts. Every build carries the same signature, so access granted once survives updates. macOS has no pop-up for Full Disk Access, so on first launch a Home card explains it, opens the right Settings page, and notices when the switch is on.

**Its own look: Linework.** File Scout uses Linework, the design system shared by all my tools: ink on white or dark, thin lines, and isometric line figures for empty states. The figures are drawn by File Scout's own small isometric engine. Hairline's figures were a close fit, but porting its artwork would have meant carrying its licence notice, so I chose to draw our own.

**Speed is the floor, defined as numbers.** `filescout-bench` builds a folder of about 100,000 items and runs eight checks on every build (median of five runs): first rows ready in 100 ms, first rows drawn in the real window in 100 ms, all items read in 600 ms, name sort in 250 ms, date sort in 150 ms, the name index built in 15 s, a name search in 50 ms and a one-letter search in 50 ms. It fails if any check is missed. On my Mac the whole folder reads in roughly 140 to 260 ms depending on load, against about 300 to 360 ms for macOS's standard file reader, and the window check is the one that runs closest to its limit.

| Complaint | What File Scout does |
|---|---|
| Large folders open slowly | `getattrlistbulk` reads thousands of items per system call on a background queue. A small first batch shows rows almost at once, then the rest stream in. |
| Scrolling stutters | AppKit table and outline views only create views for visible rows. Icons are cached per file type. |
| Sorting freezes the window | Sorting runs off the main thread on precomputed natural-order byte keys. |
| Changes cause a full rescan | FSEvents reports the exact paths that changed, and only those are updated in place. |
| Search is slow or incomplete | Spotlight answers first. A SQLite FTS5 trigram filename index covers what Spotlight skips. Results stream in, and each keystroke cancels the previous search. |

**Native Swift and AppKit, built on the user's Mac.** No Electron and no web view. I asked whether Rust or another language would make sense; for the Mac app it wouldn't, because nearly all the time goes to the file system, SQLite and AppKit drawing, and Rust would have to reach AppKit through a bridge. It only makes sense later as a shared engine for other platforms, with the Mac interface staying in Swift. The setup script builds with Apple's free Command Line Tools and falls back to an older SDK when the default one is newer than the compiler.

**Core logic kept free of AppKit**, so a Windows version can swap in Windows' own fast paths rather than be a rewrite.

**Open source, no paid services.** MIT licensed.

### Not yet

Tabs, a column or icon view, tags, and a Windows version. These are the honest gaps against Finder and Explorer.

### Rejected

Rust for the Mac app, for the reason above. A cross-platform UI toolkit, since it would sit between the app and the exact APIs that make it fast. Porting Hairline's empty-state figures, in favour of drawing original ones.

## Build plan

- [x] Fast core: batched reads, natural sort, FSEvents updates, Spotlight plus FTS5 search, speed budget
- [x] Renamed from Treeline to File Scout
- [x] Linework look, logo and wordmark, original empty-state figures
- [x] Path bar with copy and paste of paths, Back, Forward, Up, hold-Back history stack
- [x] Tree, list and path bar always in sync, with a self-check
- [x] Hover feedback in both panels, haptics and optional sounds
- [x] Home page: Quick access, recent files, favorites, drives and cloud drives
- [x] File operations: clipboard, drag and drop, New Folder, Rename, Duplicate, Trash with Put Back, rectangle selection
- [x] Finder and Explorer-style right-click menus, Quick Look, Get Info
- [x] Icon tips with shortcuts, built-in guide, Settings button
- [x] Stable local signing so permissions survive updates, plus a Full Disk Access card
- [ ] Tabs, column and icon views, tags
- [ ] Windows version on the same Core design

## What this demonstrates

Finding the real selling point by building: it began as a speed project and became a UX one, because that is where my own use kept pointing. It also shows two other things. "Fast" was turned into budgets a build must pass, and "in sync" was turned into a self-check, so neither quality rests on impressions alone. And when a check passed while the bug was still there, the check was made stricter rather than trusted.
