# File Scout: Product Context

## Origin

I started File Scout because file browsers were slow where I needed them: big folders took seconds to open, sorting froze the window, and search missed things. Building it showed me something else. Speed only matters to a few people, a few times a day. What everyone runs into, all day long, is how the browser *feels*. The sidebar and the window disagree about where you are. Hovering does nothing. Copying a path takes a detour. Every update asks for folder access again. So File Scout's pitch became **a file explorer that is nicer to use than Finder**, and it keeps the speed work as its floor.

## The user and the job

The user is anyone who moves around their files all day: projects, downloads, documents, cloud drives. The job is "take me to the thing, show me where I am, and let me act on it without thinking." File Scout is a full everyday explorer, not a narrow tool. It is one window with a tree, a list and a path bar that always agree, a Home page to start from, and the file operations people expect.

## Product decisions and tradeoffs

**Every part of the window answers the person.** The folder tree, the list and the path bar always show the same place. Pick a folder in any of them and the other two follow. Hovering a folder in either panel outlines it in the other and previews it in the path bar, and folder lids lift as the pointer passes. Feedback is optional and quiet: soft synthesised sounds (off by default) and Force Touch haptics (on). A self-check (`FileScout --sync-check`) walks every way of moving around (tree clicks, list opens, typed and pasted paths, links, back, forward, up, Home, Trash, new folders) and fails the build if the three disagree or the selection isn't drawn.

**Paths are first-class.** ⌥⌘C copies a path. Pasting a path with ⌘V or ⌘L goes there and selects the file. The path bar shows where you are and previews where a click will take you.

**A Home page instead of a folder.** File Scout opens on Home, modelled on Windows 11 Explorer's: Quick access tiles, drives with free space (iCloud Drive and Google Drive detected automatically), and recent files and favorites (⌘D).

**Discoverable by design.** Every top-bar icon shows a tip with its name, its shortcut and one line on what it does. A built-in guide (⌘/) lists the rest. The same full right-click menu appears in the list, the tree and on Home: Open With, Quick Look, Get Info, Compress, Make Alias, New Folder with Selection, Share, Open in Terminal and Eject. Holding Back shows the whole history as a stack of cards.

**Permissions asked once, kept forever.** macOS ties privacy permissions to an app's signature. An ad-hoc signature changes with every build, so each update looked like a new app. Setup now makes a free, local "File Scout Local Signing" certificate in its own keychain. It needs no Apple Developer ID and no prompts. Every build carries the same signature, so access granted once survives updates. macOS has no pop-up for Full Disk Access, so on first launch a Home card explains it, opens the right Settings page, and notices when the switch is on.

**Its own look: Linework.** File Scout uses Linework, the design system shared by all my tools: ink on white or dark, thin lines, and original isometric line figures for empty states. The figures are drawn in code, inspired by Hairline but not copied from it.

**Speed is the floor, defined as numbers.** `filescout-bench` builds a 100,000-item folder and checks a budget on every build (median of five runs): first rows ready in 100 ms, first rows drawn in the real window in 100 ms, all items read in 600 ms, name sort in 250 ms, date sort in 150 ms, index search in 50 ms. It fails the build if any check is missed.

| Complaint | What File Scout does |
|---|---|
| Large folders open slowly | `getattrlistbulk` reads thousands of items per system call on a background queue. A small first batch shows rows almost at once, then the rest stream in. |
| Scrolling stutters | AppKit table and outline views only create views for visible rows. Icons are cached per file type. |
| Sorting freezes the window | Sorting runs off the main thread on precomputed natural-order byte keys. |
| Changes cause a full rescan | FSEvents reports the exact paths that changed, and only those are updated in place. |
| Search is slow or incomplete | Spotlight answers first. A SQLite FTS5 trigram filename index covers what Spotlight skips. Results stream in, and each keystroke cancels the previous search. |

**Native Swift and AppKit, built on the user's Mac.** No Electron and no web view. The setup script builds with Apple's free Command Line Tools and falls back to an older SDK when the default one is newer than the compiler.

**Core logic kept free of AppKit**, so a Windows version can swap in Windows' own fast paths rather than be a rewrite.

**Open source, no paid services.** MIT licensed.

### Not yet

Tabs, a column or icon view, tags, and a Windows version. These are the honest gaps against Finder and Explorer.

## Build plan

- [x] Fast core: batched reads, natural sort, FSEvents updates, Spotlight plus FTS5 search, speed budget
- [x] Linework look, logo and wordmark, original empty-state figures
- [x] Path bar with copy and paste of paths, Back, Forward, Up, hold-Back history stack
- [x] Tree, list and path bar always in sync, with a self-check
- [x] Hover feedback in both panels, haptics and optional sounds
- [x] Home page: Quick access, recent files, favorites, drives and cloud drives
- [x] File operations: clipboard, drag and drop, New Folder, Rename, Duplicate, Trash with Put Back, rectangle selection
- [x] Finder and Explorer-style right-click menus, Quick Look, Get Info
- [x] Icon tips with shortcuts, built-in guide
- [x] Stable local signing so permissions survive updates, plus a Full Disk Access card
- [ ] Tabs, column and icon views, tags
- [ ] Windows version on the same Core design

## What this demonstrates

Finding the real selling point by building: it began as a speed project and became a UX one. It also shows two other things. "Fast" was turned into budgets a build must pass, and "in sync" was turned into a self-check, so neither quality rests on impressions alone.
