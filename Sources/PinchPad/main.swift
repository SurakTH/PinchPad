import AppKit
import Foundation

if CommandLine.arguments.contains("--dump-catalog") {
    let settings = AppSettings.load()
    let scanner = AppScanner()
    let apps = scanner.scan(
        scanHomeContainers: settings.scanHomeContainers,
        customFolders: settings.customFolders
    )
    let utilitiesCount = apps.filter(\.isUtility).count
    let homePrefix = FileManager.default.homeDirectoryForCurrentUser.path
    let homeApps = apps.filter { $0.path.hasPrefix(homePrefix) }

    print("PinchPad Catalog Dump")
    print("Total apps: \(apps.count)")
    print("Utilities (grouped into Other): \(utilitiesCount)")
    print("Home apps (\(homeApps.count)): \(homeApps.map(\.name).joined(separator: ", "))")
    print("--- Sample Apps ---")
    for app in apps.prefix(15) {
        print("- \(app.name) [\(app.id)] -> \(app.path)")
    }
    exit(0)
}

if CommandLine.arguments.contains("--test-layout") {
    func assertEntries(_ actual: [GridEntry], _ expected: [String], _ label: String) {
        let actualNames = actual.map { entry -> String in
            switch entry {
            case .app(let id): return id
            case .folder(let f): return "F:\(f.name)(\(f.appIDs.joined(separator: ",")))"
            }
        }
        guard actualNames == expected else {
            fputs("FAILED [\(label)]: expected \(expected), got \(actualNames)\n", stderr)
            exit(1)
        }
    }

    // 1. Same-page forward move 0 -> 2
    let s1 = LayoutStore(initialState: LayoutState(pages: [PageItem(entries: [.app("A"), .app("B"), .app("C"), .app("D")])]), persist: false)
    s1.moveEntry(fromPage: 0, fromIndex: 0, toPage: 0, toIndex: 2, pageCapacity: 35)
    assertEntries(s1.state.pages[0].entries, ["B", "C", "A", "D"], "forward 0->2")

    // 2. Same-page move to last slot 0 -> 3
    let s2 = LayoutStore(initialState: LayoutState(pages: [PageItem(entries: [.app("A"), .app("B"), .app("C"), .app("D")])]), persist: false)
    s2.moveEntry(fromPage: 0, fromIndex: 0, toPage: 0, toIndex: 3, pageCapacity: 35)
    assertEntries(s2.state.pages[0].entries, ["B", "C", "D", "A"], "forward 0->last")

    // 3. Same-page backward move 3 -> 0
    let s3 = LayoutStore(initialState: LayoutState(pages: [PageItem(entries: [.app("A"), .app("B"), .app("C"), .app("D")])]), persist: false)
    s3.moveEntry(fromPage: 0, fromIndex: 3, toPage: 0, toIndex: 0, pageCapacity: 35)
    assertEntries(s3.state.pages[0].entries, ["D", "A", "B", "C"], "backward 3->0")

    // 4. Cross-page move (0, 1) -> (1, 1)
    let s4 = LayoutStore(initialState: LayoutState(pages: [
        PageItem(entries: [.app("A"), .app("B"), .app("C")]),
        PageItem(entries: [.app("D"), .app("E")])
    ]), persist: false)
    s4.moveEntry(fromPage: 0, fromIndex: 1, toPage: 1, toIndex: 1, pageCapacity: 35)
    assertEntries(s4.state.pages[0].entries, ["A", "C"], "cross-page source")
    assertEntries(s4.state.pages[1].entries, ["D", "B", "E"], "cross-page dest")

    // 5. Combine into folder
    let s5 = LayoutStore(initialState: LayoutState(pages: [PageItem(entries: [.app("A"), .app("B"), .app("C")])]), persist: false)
    s5.combineEntries(sourcePage: 0, sourceIndex: 0, targetPage: 0, targetIndex: 1)
    assertEntries(s5.state.pages[0].entries, ["F:Folder(B,A)", "C"], "combine folder")

    // 6. Remember lastPageIndex
    let s6 = LayoutStore(initialState: LayoutState(pages: [
        PageItem(entries: [.app("A")]),
        PageItem(entries: [.app("B")]),
        PageItem(entries: [.app("C")])
    ]), persist: false)
    s6.setLastPageIndex(2)
    guard s6.state.lastPageIndex == 2 else {
        fputs("FAILED [lastPageIndex]: expected 2, got \(s6.state.lastPageIndex)\n", stderr)
        exit(1)
    }

    // 7. Reconcile with empty apps preserves existing layout
    let s7 = LayoutStore(initialState: LayoutState(pages: [PageItem(entries: [.app("A"), .app("B")])]), persist: false)
    s7.reconcile(with: [], pageCapacity: 35)
    assertEntries(s7.state.pages[0].entries, ["A", "B"], "reconcile empty apps guard")

    // 8. Reflow clamps out-of-bounds lastPageIndex
    let s8 = LayoutStore(initialState: LayoutState(pages: [
        PageItem(entries: [.app("A")]),
        PageItem(entries: [.app("B")]),
        PageItem(entries: [.app("C")])
    ], lastPageIndex: 2), persist: false)
    s8.reflow(pageCapacity: 35)
    guard s8.state.lastPageIndex == 0 else {
        fputs("FAILED [reflow lastPageIndex clamp]: expected 0, got \(s8.state.lastPageIndex)\n", stderr)
        exit(1)
    }

    print("All layout tests passed!")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
