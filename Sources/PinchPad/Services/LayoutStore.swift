import Foundation

final class LayoutStore {
    enum SortOption: String, CaseIterable {
        case nameAscending = "Name (A → Z)"
        case nameDescending = "Name (Z → A)"
        case appleFirst = "Apple Apps First (A → Z)"
        case recentlyUpdated = "Recently Installed / Updated"
    }

    private(set) var state: LayoutState
    private let shouldPersist: Bool

    static var fileURL: URL {
        AppSettings.supportDirectory.appendingPathComponent("layout.json")
    }

    init() {
        self.shouldPersist = true
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode(LayoutState.self, from: data) {
            self.state = decoded
        } else {
            self.state = LayoutState()
        }
    }

    init(initialState: LayoutState, persist: Bool = false) {
        self.state = initialState
        self.shouldPersist = persist
    }

    func save() {
        guard shouldPersist else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: AppSettings.supportDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(state) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }

    func setLastPageIndex(_ index: Int) {
        let clamped = max(0, min(index, max(0, state.pages.count - 1)))
        if state.lastPageIndex != clamped {
            state.lastPageIndex = clamped
            save()
        }
    }

    func resetLayout(with apps: [AppItem], pageCapacity: Int) {
        let hidden = state.hiddenAppIDs
        state = buildInitialLayout(apps: apps, hiddenAppIDs: hidden, pageCapacity: pageCapacity)
        state.lastPageIndex = 0
        save()
    }

    func reconcile(with apps: [AppItem], pageCapacity: Int) {
        guard !apps.isEmpty else { return }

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

        let clampedLast = max(0, min(state.lastPageIndex, max(0, newPages.count - 1)))
        if newPages != state.pages || state.lastPageIndex != clampedLast {
            state.pages = newPages
            state.lastPageIndex = clampedLast
            save()
        }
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

    // MARK: - Sort & Auto-Organize

    func sortLayout(by option: SortOption, apps: [AppItem], pageCapacity: Int) {
        let appMap = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })

        func compareAppIDs(_ lhsID: String, _ rhsID: String) -> Bool {
            let lhs = appMap[lhsID]
            let rhs = appMap[rhsID]
            let lName = lhs?.name ?? lhsID
            let rName = rhs?.name ?? rhsID
            switch option {
            case .nameAscending:
                return lName.localizedCaseInsensitiveCompare(rName) == .orderedAscending
            case .nameDescending:
                return lName.localizedCaseInsensitiveCompare(rName) == .orderedDescending
            case .appleFirst:
                let lApple = lhs?.bundleID?.hasPrefix("com.apple.") ?? false
                let rApple = rhs?.bundleID?.hasPrefix("com.apple.") ?? false
                if lApple != rApple { return lApple }
                return lName.localizedCaseInsensitiveCompare(rName) == .orderedAscending
            case .recentlyUpdated:
                let lTime = lhs?.mtime ?? 0
                let rTime = rhs?.mtime ?? 0
                if lTime != rTime { return lTime > rTime }
                return lName.localizedCaseInsensitiveCompare(rName) == .orderedAscending
            }
        }

        var flat = state.pages.flatMap(\.entries).map { entry -> GridEntry in
            if case .folder(var folder) = entry {
                folder.appIDs.sort(by: compareAppIDs)
                return .folder(folder)
            }
            return entry
        }

        func entryName(_ entry: GridEntry) -> String {
            switch entry {
            case .app(let id): return appMap[id]?.name ?? id
            case .folder(let f): return f.name
            }
        }

        func entryIsApple(_ entry: GridEntry) -> Bool {
            switch entry {
            case .app(let id): return appMap[id]?.bundleID?.hasPrefix("com.apple.") ?? false
            case .folder: return false
            }
        }

        func entryMtime(_ entry: GridEntry) -> TimeInterval {
            switch entry {
            case .app(let id): return appMap[id]?.mtime ?? 0
            case .folder(let f): return f.appIDs.compactMap { appMap[$0]?.mtime }.max() ?? 0
            }
        }

        flat.sort { lhs, rhs in
            switch option {
            case .nameAscending:
                return entryName(lhs).localizedCaseInsensitiveCompare(entryName(rhs)) == .orderedAscending
            case .nameDescending:
                return entryName(lhs).localizedCaseInsensitiveCompare(entryName(rhs)) == .orderedDescending
            case .appleFirst:
                let lApple = entryIsApple(lhs)
                let rApple = entryIsApple(rhs)
                if lApple != rApple { return lApple }
                return entryName(lhs).localizedCaseInsensitiveCompare(entryName(rhs)) == .orderedAscending
            case .recentlyUpdated:
                let lTime = entryMtime(lhs)
                let rTime = entryMtime(rhs)
                if lTime != rTime { return lTime > rTime }
                return entryName(lhs).localizedCaseInsensitiveCompare(entryName(rhs)) == .orderedAscending
            }
        }

        let cap = max(1, pageCapacity)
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
        state.lastPageIndex = max(0, min(state.lastPageIndex, max(0, newPages.count - 1)))
        save()
    }

    func autoOrganizeByCategory(apps: [AppItem], pageCapacity: Int) {
        let visibleApps = apps.filter { !state.hiddenAppIDs.contains($0.id) }
        var buckets: [String: [AppItem]] = [:]
        var uncategorized: [AppItem] = []

        for app in visibleApps {
            if app.isUtility {
                buckets["Other", default: []].append(app)
            } else if let folderName = categoryFolderName(for: app.category) {
                buckets[folderName, default: []].append(app)
            } else {
                uncategorized.append(app)
            }
        }

        var folders: [FolderItem] = []
        for (name, items) in buckets {
            if items.count >= 2 || name == "Other" {
                let sortedIDs = items
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                    .map(\.id)
                folders.append(FolderItem(id: UUID().uuidString, name: name, appIDs: sortedIDs))
            } else {
                uncategorized.append(contentsOf: items)
            }
        }

        uncategorized.sort { lhs, rhs in
            let lApple = lhs.bundleID?.hasPrefix("com.apple.") ?? false
            let rApple = rhs.bundleID?.hasPrefix("com.apple.") ?? false
            if lApple != rApple { return lApple }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        folders.sort { lhs, rhs in
            if lhs.name == "Other" { return false }
            if rhs.name == "Other" { return true }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        var allEntries: [GridEntry] = uncategorized.map { .app($0.id) }
        allEntries.append(contentsOf: folders.map { .folder($0) })

        let cap = max(1, pageCapacity)
        var newPages: [PageItem] = []
        var idx = 0
        while idx < allEntries.count {
            let end = min(idx + cap, allEntries.count)
            newPages.append(PageItem(entries: Array(allEntries[idx..<end])))
            idx = end
        }
        if newPages.isEmpty {
            newPages.append(PageItem(entries: []))
        }
        state.pages = newPages
        state.lastPageIndex = max(0, min(state.lastPageIndex, max(0, newPages.count - 1)))
        save()
    }

    private func categoryFolderName(for rawCategory: String?) -> String? {
        guard let raw = rawCategory?.lowercased(), !raw.isEmpty else { return nil }
        if raw.contains("developer-tools") { return "Developer" }
        if raw.contains("games") { return "Games" }
        if raw.contains("productivity") || raw.contains("business") || raw.contains("finance") { return "Productivity" }
        if raw.contains("graphics-design") || raw.contains("photography") || raw.contains("video") || raw.contains("music") || raw.contains("entertainment") {
            return "Media & Creative"
        }
        if raw.contains("social-networking") || raw.contains("communication") || raw.contains("news") { return "Social" }
        if raw.contains("education") || raw.contains("reference") || raw.contains("books") { return "Education" }
        return nil
    }

    // MARK: - Grid Mutations

    @discardableResult
    func createNewPageIfNeeded() -> Int {
        if let last = state.pages.last, last.entries.isEmpty {
            return state.pages.count - 1
        }
        state.pages.append(PageItem(entries: []))
        return state.pages.count - 1
    }

    func moveEntry(fromPage: Int, fromIndex: Int, toPage: Int, toIndex: Int, pageCapacity: Int) {
        guard fromPage >= 0, fromPage < state.pages.count,
              fromIndex >= 0, fromIndex < state.pages[fromPage].entries.count else { return }

        let item = state.pages[fromPage].entries.remove(at: fromIndex)
        let targetPage = max(0, toPage)
        while targetPage >= state.pages.count {
            state.pages.append(PageItem(entries: []))
        }

        let insertIndex = max(0, min(toIndex, state.pages[targetPage].entries.count))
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
        unhideApps([appID], pageCapacity: pageCapacity)
    }

    func unhideApps(_ appIDs: [String], pageCapacity: Int) {
        guard !appIDs.isEmpty else { return }
        for appID in appIDs {
            state.hiddenAppIDs.remove(appID)
            if state.pages.isEmpty {
                state.pages.append(PageItem(entries: [.app(appID)]))
            } else {
                state.pages[state.pages.count - 1].entries.append(.app(appID))
            }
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
        state.lastPageIndex = max(0, min(state.lastPageIndex, max(0, newPages.count - 1)))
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
        state.lastPageIndex = max(0, min(state.lastPageIndex, max(0, state.pages.count - 1)))
    }
}
