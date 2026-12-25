import AppKit

/// `FileScout --sync-check`: walks every way of moving around (tree clicks, list
/// opens, typed and pasted paths, links, back, forward, up, Home, Trash, a folder
/// made after the tree read its parent) and checks after each that the path bar,
/// the list and the tree all show the same place. Works in a scratch folder it
/// makes in your home folder and removes afterwards. Exit 0 when all agree.
extension MainWindowController {

    private struct Step { let name: String; let act: () -> Void; let expect: () -> String
        var arrows: [(String, Bool)] = []     // folders in the tree, and whether each should have an arrow
        var problem: () -> String? = { nil }  // anything else to check once the place is right
    }

    func runSyncCheck() {
        let fm = FileManager.default
        let box = NSHomeDirectory() + "/File Scout sync check"
        try? fm.removeItem(atPath: box)
        for d in ["a/b/c", "a/d", "e"] { try? fm.createDirectory(atPath: box + "/" + d, withIntermediateDirectories: true) }
        try? fm.createSymbolicLink(atPath: box + "/link to b", withDestinationPath: box + "/a/b")
        let tree = box + "/arrows"
        for d in ["has a folder/x", "has nothing", "has only files", "has only an app/Some.app", "has only hidden/.x"] {
            try? fm.createDirectory(atPath: tree + "/" + d, withIntermediateDirectories: true)
        }
        fm.createFile(atPath: tree + "/has only files/note.txt", contents: nil)
        let trash = MainWindowController.trashPath
        let home = NSHomeDirectory()

        var steps: [Step] = [
            Step(name: "Home page", act: { self.go(to: Home.key) }, expect: { Home.key }),
            Step(name: "tree click: home folder", act: { _ = self.sidebar.pickForCheck(home) }, expect: { home }),
            Step(name: "list open: scratch folder", act: { self.go(to: box) }, expect: { box }),
            Step(name: "list open: a", act: { self.go(to: box + "/a") }, expect: { box + "/a" }),
            Step(name: "tree click: a/b (in the open branch)", act: { _ = self.sidebar.pickForCheck(box + "/a/b") }, expect: { box + "/a/b" }),
            Step(name: "typed path: a/b/c", act: { self.goToPath(box + "/a/b/c") }, expect: { box + "/a/b/c" }),
            Step(name: "up", act: { self.goUp() }, expect: { box + "/a/b" }),
            Step(name: "back", act: { self.goBack() }, expect: { box + "/a/b/c" }),
            Step(name: "forward", act: { self.goForward() }, expect: { box + "/a/b" }),
            Step(name: "pasted path with ~", act: { self.goToPath("~/File Scout sync check/a/d") }, expect: { box + "/a/d" }),
            Step(name: "path box: ~ path", act: { self.pathBar.enterForCheck { _ in "~/File Scout sync check/a/b" } }, expect: { box + "/a/b" }),
            Step(name: "path box: ~ path from Terminal", act: { self.pathBar.enterForCheck { _ in "~/File\\ Scout\\ sync\\ check/a/d\n" } }, expect: { box + "/a/d" }),
            Step(name: "path box: ~ path in backticks", act: { self.pathBar.enterForCheck { _ in "`~/File Scout sync check/a/b`" } }, expect: { box + "/a/b" }),
            Step(name: "path box: ~ path pasted after the open path", act: { self.pathBar.enterForCheck { $0 + "~/File Scout sync check/a/d" } }, expect: { box + "/a/d" }),
            Step(name: "link opens its folder", act: { self.goToPath(box + "/link to b") }, expect: { box + "/a/b" }),
            Step(name: "folder made after the tree read its parent", act: {
                try? fm.createDirectory(atPath: box + "/a/new one", withIntermediateDirectories: false)
                self.go(to: box + "/a/new one")
            }, expect: { box + "/a/new one" }),
            Step(name: "arrows: only folders with subfolders have one", act: { self.go(to: tree) }, expect: { tree }, arrows: [
                (tree + "/has a folder", true), (tree + "/has nothing", false), (tree + "/has only files", false),
                (tree + "/has only an app", false), (tree + "/has only hidden", false)]),
            Step(name: "arrows: follow folders being added and removed", act: {
                try? fm.createDirectory(atPath: tree + "/has nothing/new", withIntermediateDirectories: false)
                try? fm.removeItem(atPath: tree + "/has a folder/x")
                self.sidebar.recheckArrows()
            }, expect: { tree }, arrows: [(tree + "/has nothing", true), (tree + "/has a folder", false)]),
            Step(name: "list open: a folder made after the check", act: { self.go(to: box + "/a/new one") }, expect: { box + "/a/new one" }),
            Step(name: "Home page again", act: { self.go(to: Home.key) }, expect: { Home.key }),
            Step(name: "Home: only the part under the pointer lights up while scrolling", act: {}, expect: { Home.key },
                 problem: { self.homeView.hoverProblemForCheck() }),
            Step(name: "back from Home", act: { self.goBack() }, expect: { box + "/a/new one" }),
            Step(name: "Trash", act: { self.go(to: trash) }, expect: { trash }),
            Step(name: "path bar step: scratch folder", act: { self.pathBar.onGo?(box) }, expect: { box }),
            Step(name: "path bar Home", act: { self.pathBar.onGo?(Home.key) }, expect: { Home.key }),
        ]
        var failed = 0
        let total = steps.count
        func next() {
            guard !steps.isEmpty else {
                let tracked = self.sidebar.hoverTracked
                if !tracked { failed += 1 }
                print(tracked ? "PASS  tree hover tracking attached" : "FAIL  tree hover tracking missing (hover can't show in the side panel)")
                try? fm.removeItem(atPath: box)
                print(failed == 0 ? "sync-check: all \(total) steps agree" : "sync-check: \(failed) step(s) out of sync")
                fflush(stdout)
                exit(failed == 0 ? 0 : 1)
            }
            let s = steps.removeFirst()
            s.act()
            let started = Date()
            func poll() {
                let want = s.expect()
                let listAt = self.atHome ? Home.key : self.model.path
                let bar = self.pathBar.path
                let tree = self.sidebar.selectedPath ?? "(nothing)"
                let shown = self.sidebar.selectionVisible
                let wrong = s.arrows.filter { self.sidebar.arrowForCheck($0.0) != $0.1 }
                let placed = listAt == want && bar == want && tree == want && shown && wrong.isEmpty
                let problem = placed ? s.problem() : nil
                let ok = placed && problem == nil
                if ok || Date().timeIntervalSince(started) > 3 {
                    let ms = Int(Date().timeIntervalSince(started) * 1000)
                    if ok {
                        print("PASS  \(s.name)  (\(ms) ms)")
                    } else {
                        failed += 1
                        print("FAIL  \(s.name): want \(want)\n      list \(listAt)\n      path bar \(bar)\n      tree \(tree)\n      tree selection drawn \(shown)")
                        if let problem = problem { print("      \(problem)") }
                        for w in wrong {
                            let has = self.sidebar.arrowForCheck(w.0).map { $0 ? "an arrow" : "no arrow" } ?? "row not on screen, or arrow out of date"
                            print("      \((w.0 as NSString).lastPathComponent): want \(w.1 ? "an arrow" : "no arrow"), has \(has)")
                        }
                    }
                    fflush(stdout)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { next() }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { next() }
    }
}
