import AppKit

/// The Home page's places: Quick access folders, Favorites, and cloud drives.
enum Home {
    /// Stands for the Home page wherever a path goes (history, the tree, the path bar).
    static let key = "home:"

    private static let quickKey = "quickAccess", favKey = "favorites"
    private static let home = NSHomeDirectory()

    static var standardFolders: [String] {
        ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"].map { home + "/" + $0 }
    }

    /// Quick access tiles: the standard folders until the person pins or unpins one.
    static var quickAccess: [String] {
        get {
            let list = UserDefaults.standard.stringArray(forKey: quickKey) ?? standardFolders
            return list.filter { FileManager.default.fileExists(atPath: $0) }
        }
        set { UserDefaults.standard.set(newValue, forKey: quickKey) }
    }
    static func pin(_ p: String) { if !quickAccess.contains(p) { quickAccess = quickAccess + [p] } }
    static func unpin(_ p: String) { quickAccess = quickAccess.filter { $0 != p } }

    static var favorites: [String] {
        get { (UserDefaults.standard.stringArray(forKey: favKey) ?? []) }
        set { UserDefaults.standard.set(newValue, forKey: favKey) }
    }
    static func isFavorite(_ p: String) -> Bool { favorites.contains(p) }
    /// Stars the paths, or unstars them when all are already starred. Returns true when starred.
    @discardableResult static func toggleFavorites(_ paths: [String]) -> Bool {
        if !paths.isEmpty && paths.allSatisfy(isFavorite) {
            favorites = favorites.filter { !paths.contains($0) }
            return false
        }
        favorites = favorites + paths.filter { !isFavorite($0) }
        return true
    }
}

/// A cloud drive synced to this Mac. Found by looking, no sign-in or service needed:
/// iCloud Drive lives in ~/Library/Mobile Documents, and the File Provider apps
/// (Google Drive, OneDrive, Dropbox, Box, ...) each make a folder in ~/Library/CloudStorage.
struct CloudDrive {
    let path: String
    let name: String       // "Google Drive"
    let account: String    // what the folder name says after the provider, if anything

    static func all() -> [CloudDrive] {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        var out: [CloudDrive] = []
        let icloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        if fm.fileExists(atPath: icloud) { out.append(CloudDrive(path: icloud, name: "iCloud Drive", account: "")) }
        let root = home + "/Library/CloudStorage"
        let names = ((try? fm.contentsOfDirectory(atPath: root)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        for n in names {
            let (provider, account) = split(n)
            out.append(CloudDrive(path: root + "/" + n, name: provider, account: account))
        }
        return out
    }

    /// "GoogleDrive-name@example.com" -> ("Google Drive", "name@example.com").
    private static func split(_ folder: String) -> (String, String) {
        let known: [(String, String)] = [("GoogleDrive", "Google Drive"), ("OneDrive", "OneDrive"), ("Dropbox", "Dropbox"),
                                         ("Box", "Box"), ("pCloud", "pCloud"), ("ProtonDrive", "Proton Drive"),
                                         ("SynologyDrive", "Synology Drive"), ("Nextcloud", "Nextcloud"), ("MEGA", "MEGA")]
        let parts = folder.split(separator: "-", maxSplits: 1).map(String.init)
        let head = parts.first ?? folder
        let rest = parts.count > 1 ? parts[1] : ""
        if let k = known.first(where: { $0.0.caseInsensitiveCompare(head) == .orderedSame }) {
            // Box names its folder "Box-Box"; OneDrive uses "OneDrive-Personal".
            return (k.1, rest == head ? "" : rest)
        }
        return (head, rest)
    }

    /// The cloud drive a path is inside, if any.
    static func containing(_ path: String, in drives: [CloudDrive]) -> CloudDrive? {
        drives.filter { path == $0.path || path.hasPrefix($0.path + "/") }.max { $0.path.count < $1.path.count }
    }

    /// Looked up once a second at most: the path bar asks on every navigation.
    private static var cached: (Date, [CloudDrive]) = (.distantPast, [])
    static var current: [CloudDrive] {
        if Date().timeIntervalSince(cached.0) > 1 { cached = (Date(), all()) }
        return cached.1
    }
}
