# File Scout for other apps

From 0.9.0, Srivar's other Mac apps show and pick files in File Scout instead of Finder, when File Scout is installed. Without File Scout (or with its **Use for my other apps** switch off, in the settings popover) they use Finder and the system dialogs as before. Nothing changes the Mac's default file manager.

## Show a folder or a file

```
open -a "$HOME/Applications/File Scout/File Scout.app" <path>
```

A folder opens in the File Scout window; a file opens its folder with the file selected. This works whether File Scout is running or not. (File Scout is listed in **Open With** for folders, at the lowest rank, so it never becomes the default.)

## Pick files, a folder, or where to save

```
open -n -W -a ".../File Scout.app" --args --pick file|files|folder|save --reply /tmp/x/reply.json \
     [--from "Clearflow"] [--title "Open a diagram"] [--start <folder or file>] [--types mmd,md] [--name diagram.svg]
```

`-n` opens a separate File Scout window just for this; `-W` waits until it closes. The window is the whole File Scout (tree, search, Home, New Folder) with a bar at the bottom: what is being asked for, a name field when saving, **Cancel** and **Choose**.

- `file` / `files`: double-click (or Return) on a file chooses it; only files with the `--types` extensions can be chosen.
- `folder`: **Choose** takes the selected folder, or the open folder when none is selected. Double-click still goes into a folder.
- `save`: type a name; **Save** answers the open folder + name, asking first before replacing a file. Double-clicking a file takes its name.

The answer is written to the reply file before the window quits:

```json
{"ok": true, "paths": ["/Users/me/Documents/a.mmd"]}
{"ok": false, "paths": []}
```

`ok: false` means cancelled (Cancel, the red button, ⌘W or ⌘Q). Launching through `open` (not running the binary as a child process) keeps File Scout its own app for macOS privacy, so its folder access and Full Disk Access apply.

## Helpers

Copy one of these into an app as is (keep the copies identical):

- [`integration/filescout_bridge.py`](integration/filescout_bridge.py), for Python apps: `reveal(path)` returns False when File Scout can't be used; `pick(kind, app=..., types=..., start=..., name=...)` returns a list of paths, None when cancelled, or `UNAVAILABLE` (then show the system dialog).
- [`integration/FileScoutBridge.swift`](integration/FileScoutBridge.swift), for Swift apps: `FileScoutBridge.reveal(url)` and `FileScoutBridge.pick(...)` with the same meaning.

Both use File Scout only when it is installed in `~/Applications/File Scout`, `/Applications/File Scout` or straight in either Applications folder, is 0.9.0 or newer, and its `ServeOtherApps` preference is not off. Set `FILESCOUT_OFF=1` to make an app ignore File Scout.

Used by: SnapNote (Show in Finder, Open folder), DeckDrop (choose HTML, save PowerPoint, show in folder), Clearflow (open, save, export, show in folder), Sutreum (choose a folder to learn from).

## Default for folders (optional)

The **Default for folders** switch in Settings makes File Scout the Mac's file viewer, the way Path Finder and ForkLift do: Launch Services' default app for folders (`public.folder`) becomes File Scout, and the global `NSFileViewer` preference names it, so other apps' **Show in Finder** comes to File Scout once they are restarted. Finder's own windows and the Desktop still open folders in Finder, and File Scout's own **Show in Finder** asks Finder by name.

Turn the switch off to undo both. By hand: `defaults delete -g NSFileViewer`, then set Finder back as the folder handler.
