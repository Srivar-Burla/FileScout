# Publishing a File Scout update

File Scout checks this repository's **latest GitHub release**. When its tag is newer than the version it runs, it says so (a note in the corner of the screen, a card on the Home page, and **File Scout > Check for Updates…** opens the update window), and **Update now** downloads that release's source code, swaps in the `mac/` files, rebuilds with `Set up File Scout.command` (no prompts) and opens the new File Scout. No built files need to be attached to the release.

## Steps

1. Raise the version in both places (for example 0.8.0 to 0.9.0):
   - `mac/Sources/App/main.swift`: `let appVersion = "0.9.0"`
   - `mac/Set up File Scout.command`: `VERSION="0.9.0"`
2. Commit and push to `main`.
3. On GitHub, open **Releases > Draft a new release**. Create the tag `v0.9.0` on `main`, give it a title, and write the notes. The notes appear under "What's new" in the update window, so keep them short and written for people using the app (plain text reads best; Markdown symbols are shown as typed).
4. Click **Publish release**. A running File Scout picks it up within a few hours, or right away with **File Scout > Check for Updates…**.

Do not mark it as a pre-release or draft: File Scout only reads the release GitHub calls "latest". Until the first release is published, GitHub answers "no release" and File Scout simply says it is up to date.

## Notes

- The rebuild signs with the same **File Scout Local Signing** certificate as before (made once by setup), so macOS keeps folder access and Full Disk Access across the update. On a Mac without that certificate, the build is signed ad hoc and macOS asks for access again.
- Before installing, the updater copies the current files and `File Scout.app` into `File Scout backups.noindex` next to the File Scout folder (Spotlight and Launch Services skip it). If copying or the build fails, it puts them back and opens the old version.
- Favorites, view choices, sounds and the other settings live in File Scout's preferences, so updates never touch them.
- `update.log` in the File Scout folder records every failed check and every install step. The **Updates** switch in the settings popover (the sliders button) turns the automatic check off; it is stored in File Scout's preferences as `checkForUpdates`.
- Versions before 0.8.0 have no updater. Install 0.8.0 once by hand (copy the `mac/` files over the old ones and run setup again).
