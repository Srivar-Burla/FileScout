import AppKit

/// Use File Scout instead of Finder, when it is installed (see FileScout/INTEGRATION.md).
/// Copied as is into Srivar's Swift apps; the master is FileScout/integration/FileScoutBridge.swift.
///
///     if !FileScoutBridge.reveal(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
///
/// File Scout is used only when File Scout 0.9 or later is installed and its
/// "Use for my other apps" switch is on; otherwise the calls return false/nil and
/// the app does what it did before.
enum FileScoutBridge {
    static let bundleID = "local.linework.filescout"

    static var appURL: URL? {
        if ProcessInfo.processInfo.environment["FILESCOUT_OFF"] != nil { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent("Applications/File Scout/File Scout.app"),
            URL(fileURLWithPath: "/Applications/File Scout/File Scout.app"),
            home.appendingPathComponent("Applications/File Scout.app"),
            URL(fileURLWithPath: "/Applications/File Scout.app"),
        ]
        guard let app = candidates.first(where: { isNewEnough($0) }) else { return nil }
        let on = UserDefaults(suiteName: bundleID)?.object(forKey: "ServeOtherApps") as? Bool ?? true
        return on ? app : nil
    }

    private static func isNewEnough(_ app: URL) -> Bool {
        guard let b = Bundle(url: app), b.bundleIdentifier == bundleID,
              let v = b.infoDictionary?["CFBundleShortVersionString"] as? String else { return false }
        let n = v.split(separator: ".").map { Int($0) ?? 0 } + [0, 0, 0]
        return (n[0], n[1], n[2]) >= (0, 9, 0)
    }

    /// Opens a folder, or a file's folder with the file selected, in File Scout.
    /// Returns false when File Scout can't be used, so the caller uses Finder.
    @discardableResult
    static func reveal(_ url: URL) -> Bool {
        guard let app = appURL, FileManager.default.fileExists(atPath: url.path) else { return false }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: cfg, completionHandler: nil)
        return true
    }

    /// Asks for files in a File Scout window. kind: "file", "files", "folder" or "save".
    /// Calls back on the main queue with the paths, [] when cancelled, or nil when File
    /// Scout can't be used (then show NSOpenPanel / NSSavePanel instead).
    static func pick(_ kind: String, from appName: String, start: URL? = nil, types: [String] = [],
                     name: String = "", done: @escaping ([URL]?) -> Void) {
        guard let app = appURL else { done(nil); return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("filescout-pick-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let reply = dir.appendingPathComponent("reply.json")
        var args = ["-n", "-W", "-a", app.path, "--args", "--pick", kind, "--reply", reply.path, "--from", appName]
        if let s = start { args += ["--start", s.path] }
        if !types.isEmpty { args += ["--types", types.joined(separator: ",")] }
        if !name.isEmpty { args += ["--name", name] }
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = args
            var result: [URL]? = nil
            if (try? p.run()) != nil {
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    result = []
                    if let d = try? Data(contentsOf: reply),
                       let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                       j["ok"] as? Bool == true, let paths = j["paths"] as? [String] {
                        result = paths.map { URL(fileURLWithPath: $0) }
                    }
                }
            }
            try? FileManager.default.removeItem(at: dir)
            DispatchQueue.main.async { done(result) }
        }
    }
}
