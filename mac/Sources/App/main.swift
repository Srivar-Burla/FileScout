import AppKit

let appVersion = "0.2"

final class AppDelegate: NSObject, NSApplicationDelegate {
    var main: MainWindowController!

    func applicationDidFinishLaunching(_ n: Notification) {
        Theme.registerFonts()
        buildMenu()
        let args = CommandLine.arguments
        main = MainWindowController()
        let support = (NSSearchPathForDirectoriesInDomains(.applicationSupportDirectory, .userDomainMask, true).first ?? NSHomeDirectory())
        main.index = try? NameIndex(file: support + "/File Scout/names.sqlite")
        main.index?.watchAll()

        var start = NSHomeDirectory()
        if let i = args.firstIndex(of: "--measure"), i + 1 < args.count {
            main.measure = true
            start = args[i + 1]
        } else if args.count > 1, !args[1].hasPrefix("-"), FileManager.default.fileExists(atPath: args[1]) {
            start = args[1]
        }
        main.showWindow(nil)
        main.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        main.go(to: start)
        main.window?.makeFirstResponder(main.table)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            top.submenu = m
            bar.addItem(top)
        }
        func item(_ t: String, _ a: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.keyEquivalentModifierMask = mods
            return i
        }
        let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        menu("File Scout", [
            item("About File Scout", #selector(about), ""),
            .separator(),
            item("Hide File Scout", #selector(NSApplication.hide(_:)), "h"),
            item("Quit File Scout", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("File", [
            item("Open", #selector(MainWindowController.openSelection), down),
            item("Find", #selector(MainWindowController.focusSearch), "f"),
            .separator(),
            item("Close window", #selector(NSWindow.performClose(_:)), "w"),
        ])
        menu("Edit", [
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Copy path", #selector(MainWindowController.copyPath(_:)), "c", [.command, .option]),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Move item here", #selector(MainWindowController.pasteMove(_:)), "v", [.command, .option]),
            .separator(),
            item("Select all", #selector(NSText.selectAll(_:)), "a"),
        ])
        menu("View", [
            item("Show hidden files", #selector(MainWindowController.toggleHidden(_:)), ".", [.command, .shift]),
            item("Reload", #selector(MainWindowController.reload), "r"),
        ])
        menu("Go", [
            item("Back", #selector(MainWindowController.goBack), "["),
            item("Forward", #selector(MainWindowController.goForward), "]"),
            item("Enclosing folder", #selector(MainWindowController.goUp), up),
            item("Home", #selector(MainWindowController.goHome), "h", [.command, .shift]),
            .separator(),
            item("Go to path…", #selector(MainWindowController.editPath(_:)), "l"),
            item("Go to folder…", #selector(MainWindowController.editPath(_:)), "g", [.command, .shift]),
        ])
        NSApp.mainMenu = bar
    }

    @objc func about() {
        let a = NSAlert()
        a.messageText = "File Scout \(appVersion)"
        a.informativeText = "A fast file explorer with a folder tree. Open source, MIT licence."
        a.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
