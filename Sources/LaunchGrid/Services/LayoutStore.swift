import Foundation

final class LayoutStore {
    private(set) var state: LayoutState

    static var fileURL: URL {
        AppSettings.supportDirectory.appendingPathComponent("layout.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode(LayoutState.self, from: data) {
            self.state = decoded
        } else {
            self.state = LayoutState()
        }
    }

    func save() {
        let fm = FileManager.default
        try? fm.createDirectory(at: AppSettings.supportDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(state) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }

    func resetLayout(with apps: [AppItem], pageCapacity: Int) {
        let hidden = state.hiddenAppIDs
        state = buildInitialLayout(apps: apps, hiddenAppIDs: hidden, pageCapacity: pageCapacity)
        save()
    }

    func reconcile(with apps: [AppItem], pageCapacity: Int) {
        if state.pages.isEmpty {
            state = buildInitialLayout(apps: apps, hiddenAppIDs: state.hiddenAppIDs, pageCapacity: pageCapacity)
            save()
            return
        }

        let validAppIDs = Set(apps.map(\.id))
        var placedIDs = Set<String>()
        var newPages: [PageItem] = []

        for page in state.pages {
            var entries: [GridEntry] = []
            for entry in page.entries {
                switch entry {
                case .app(let id):
                    if validAppIDs.contains(id), !state.hiddenAppIDs.contains(id), !placedIDs.contains(id) {
                        entries.append(.app(id))
                        placedIDs.insert(id)
                    }
                case .folder(var folder):
                    var kept: [String] = []
                    for appID in folder.appIDs {
                        if validAppIDs.contains(appID), !state.hiddenAppIDs.contains(appID), !placedIDs.contains(appID) {
                            kept.append(appID)
                            placedIDs.insert(appID)
                        }
                    }
                    if !kept.isEmpty {
                        folder.appIDs = kept
                        entries.append(.folder(folder))
                    }
                }
            }
            if !entries.isEmpty {
                newPages.append(PageItem(entries: entries))
            }
        }

        let unplacedApps = apps.filter { !placedIDs.contains($0.id) && !state.hiddenAppIDs.contains($0.id) }
        if !unplacedApps.isEmpty {
            if newPages.isEmpty {
                newPages.append(PageItem(entries: []))
            }
            for app in unplacedApps {
                if newPages[newPages.count - 1].entries.count >= pageCapacity {
                    newPages.append(PageItem(entries: []))
                }
                newPages[newPages.count - 1].entries.append(.app(app.id))
            }
        }

        if newPages.isEmpty {
            newPages.append(PageItem(entries: []))
        }

        state.pages = newPages
        save()
    }

    private func buildInitialLayout(apps: [AppItem], hiddenAppIDs: Set<String>, pageCapacity: Int) -> LayoutState {
        let visibleApps = apps.filter { !hiddenAppIDs.contains($0.id) }
        let regularApps = visibleApps.filter { !$0.isUtility }
        let utilityApps = visibleApps.filter { $0.isUtility }

        var allEntries: [GridEntry] = regularApps.map { .app($0.id) }
        if !utilityApps.isEmpty {
            let otherFolder = FolderItem(
                id: UUID().uuidString,
                name: "Other",
                appIDs: utilityApps.map(\.id)
            )
            allEntries.append(.folder(otherFolder))
        }

        let capacity = max(1, pageCapacity)
        var pages: [PageItem] = []
        var idx = 0
        while idx < allEntries.count {
            let end = min(idx + capacity, allEntries.count)
            pages.append(PageItem(entries: Array(allEntries[idx..<end])))
            idx = end
        }
        if pages.isEmpty {
            pages.append(PageItem(entries: []))
        }
        return LayoutState(pages: pages, hiddenAppIDs: hiddenAppIDs)
    }

    func moveEntry(fromPage: Int, fromIndex: Int, toPage: Int, toIndex: Int, pageCapacity: Int) {
        guard fromPage >= 0, fromPage < state.pages.count,
              fromIndex >= 0, fromIndex < state.pages[fromPage].entries.count else { return }

        let item = state.pages[fromPage].entries.remove(at: fromIndex)
        let targetPage = max(0, toPage)
        while targetPage >= state.pages.count {
            state.pages.append(PageItem(entries: []))
        }

        var insertIndex = max(0, min(toIndex, state.pages[targetPage].entries.count))
        if fromPage == targetPage && fromIndex < insertIndex {
            insertIndex = max(0, insertIndex - 1)
        }
        insertIndex = min(insertIndex, state.pages[targetPage].entries.count)
        state.pages[targetPage].entries.insert(item, at: insertIndex)

        cascadeOverflow(pageCapacity: pageCapacity)
        pruneEmptyPages()
        save()
    }

    func combineEntries(
        sourcePage: Int,
        sourceIndex: Int,
        targetPage: Int,
        targetIndex: Int
    ) {
        guard sourcePage >= 0, sourcePage < state.pages.count,
              targetPage >= 0, targetPage < state.pages.count,
              sourceIndex >= 0, sourceIndex < state.pages[sourcePage].entries.count,
              targetIndex >= 0, targetIndex < state.pages[targetPage].entries.count else { return }
        if sourcePage == targetPage && sourceIndex == targetIndex { return }

        let sourceEntry = state.pages[sourcePage].entries[sourceIndex]
        let targetEntry = state.pages[targetPage].entries[targetIndex]

        guard case .app(let sourceAppID) = sourceEntry else { return }

        switch targetEntry {
        case .app(let targetAppID):
            let folder = FolderItem(
                id: UUID().uuidString,
                name: "Folder",
                appIDs: [targetAppID, sourceAppID]
            )
            state.pages[targetPage].entries[targetIndex] = .folder(folder)
            state.pages[sourcePage].entries.remove(at: sourceIndex)

        case .folder(var folder):
            if !folder.appIDs.contains(sourceAppID) {
                folder.appIDs.append(sourceAppID)
                state.pages[targetPage].entries[targetIndex] = .folder(folder)
            }
            state.pages[sourcePage].entries.remove(at: sourceIndex)
        }

        pruneEmptyPages()
        save()
    }

    func renameFolder(folderID: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Folder" : trimmed
        for p in state.pages.indices {
            for e in state.pages[p].entries.indices {
                if case .folder(var folder) = state.pages[p].entries[e], folder.id == folderID {
                    folder.name = finalName
                    state.pages[p].entries[e] = .folder(folder)
                    save()
                    return
                }
            }
        }
    }

    func removeAppFromFolder(appID: String, folderID: String, targetPage: Int, pageCapacity: Int) {
        for p in state.pages.indices {
            for e in state.pages[p].entries.indices {
                if case .folder(var folder) = state.pages[p].entries[e], folder.id == folderID {
                    folder.appIDs.removeAll { $0 == appID }
                    if folder.appIDs.isEmpty {
                        state.pages[p].entries.remove(at: e)
                    } else if folder.appIDs.count == 1 {
                        // Dissolve single-item folder cleanly back to app tile? Keep or dissolve — keep if user prefers, dissolve if empty.
                        state.pages[p].entries[e] = .folder(folder)
                    } else {
                        state.pages[p].entries[e] = .folder(folder)
                    }

                    let insertPage = max(0, min(targetPage, state.pages.count - 1))
                    if state.pages.isEmpty {
                        state.pages.append(PageItem(entries: [.app(appID)]))
                    } else {
                        state.pages[insertPage].entries.append(.app(appID))
                    }
                    cascadeOverflow(pageCapacity: pageCapacity)
                    pruneEmptyPages()
                    save()
                    return
                }
            }
        }
    }

    func hideApp(appID: String) {
        state.hiddenAppIDs.insert(appID)
        for p in state.pages.indices {
            state.pages[p].entries.removeAll { entry in
                if case .app(let id) = entry { return id == appID }
                return false
            }
            for e in state.pages[p].entries.indices {
                if case .folder(var folder) = state.pages[p].entries[e] {
                    folder.appIDs.removeAll { $0 == appID }
                    state.pages[p].entries[e] = .folder(folder)
                }
            }
            state.pages[p].entries.removeAll { entry in
                if case .folder(let folder) = entry { return folder.appIDs.isEmpty }
                return false
            }
        }
        pruneEmptyPages()
        save()
    }

    func unhideApp(appID: String, pageCapacity: Int) {
        state.hiddenAppIDs.remove(appID)
        if state.pages.isEmpty {
            state.pages.append(PageItem(entries: [.app(appID)]))
        } else {
            state.pages[state.pages.count - 1].entries.append(.app(appID))
        }
        cascadeOverflow(pageCapacity: pageCapacity)
        save()
    }

    func reflow(pageCapacity: Int) {
        let cap = max(1, pageCapacity)
        let flat = state.pages.flatMap(\.entries)
        var newPages: [PageItem] = []
        var idx = 0
        while idx < flat.count {
            let end = min(idx + cap, flat.count)
            newPages.append(PageItem(entries: Array(flat[idx..<end])))
            idx = end
        }
        if newPages.isEmpty {
            newPages.append(PageItem(entries: []))
        }
        state.pages = newPages
        save()
    }

    private func cascadeOverflow(pageCapacity: Int) {
        let cap = max(1, pageCapacity)
        var i = 0
        while i < state.pages.count {
            while state.pages[i].entries.count > cap {
                let overflow = state.pages[i].entries.removeLast()
                if i + 1 >= state.pages.count {
                    state.pages.append(PageItem(entries: []))
                }
                state.pages[i + 1].entries.insert(overflow, at: 0)
            }
            i += 1
        }
    }

    private func pruneEmptyPages() {
        state.pages.removeAll { $0.entries.isEmpty }
        if state.pages.isEmpty {
            state.pages.append(PageItem(entries: []))
        }
    }
}
