import Foundation

final class AppScanner {
    typealias ChangeHandler = () -> Void

    private var watchers: [DispatchSourceFileSystemObject] = []
    private var fileDescriptors: [Int32] = []
    private var debounceWorkItem: DispatchWorkItem?
    private let watchQueue = DispatchQueue(label: "com.local.pinchpad.appscanner.watch", qos: .utility)
    private let scanQueue = DispatchQueue(label: "com.local.pinchpad.appscanner.scan", qos: .utility)

    deinit {
        stopWatching()
    }

    func scanAsync(scanHomeContainers: Bool, customFolders: [String], completion: @escaping ([AppItem]) -> Void) {
        scanQueue.async { [weak self] in
            guard let self else { return }
            let items = self.scan(scanHomeContainers: scanHomeContainers, customFolders: customFolders)
            DispatchQueue.main.async {
                completion(items)
            }
        }
    }

    func scan(scanHomeContainers: Bool, customFolders: [String]) -> [AppItem] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser

        var seenResolvedPaths = Set<String>()
        var seenIDs = Set<String>()
        var results: [AppItem] = []

        func collect(from directory: URL, isUtility: Bool, allowSubfolderDepth1: Bool) {
            guard fm.fileExists(atPath: directory.path) else { return }
            let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
            guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
                return
            }

            for url in items {
                let name = url.lastPathComponent
                if name.hasSuffix(".app") {
                    if let app = makeAppItem(url: url, isUtility: isUtility, seenResolvedPaths: &seenResolvedPaths, seenIDs: &seenIDs) {
                        results.append(app)
                    }
                } else if allowSubfolderDepth1 {
                    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    if values?.isDirectory == true && values?.isSymbolicLink != true {
                        if url.path == "/Applications/Utilities" || url.path == "/System/Applications/Utilities" {
                            continue
                        }
                        if let subItems = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) {
                            for subURL in subItems where subURL.lastPathComponent.hasSuffix(".app") {
                                if let app = makeAppItem(url: subURL, isUtility: isUtility, seenResolvedPaths: &seenResolvedPaths, seenIDs: &seenIDs) {
                                    results.append(app)
                                }
                            }
                        }
                    }
                }
            }
        }

        collect(from: URL(fileURLWithPath: "/Applications", isDirectory: true), isUtility: false, allowSubfolderDepth1: true)
        collect(from: URL(fileURLWithPath: "/System/Applications", isDirectory: true), isUtility: false, allowSubfolderDepth1: false)
        collect(from: URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true), isUtility: true, allowSubfolderDepth1: false)
        collect(from: URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true), isUtility: true, allowSubfolderDepth1: false)
        collect(from: home.appendingPathComponent("Applications", isDirectory: true), isUtility: false, allowSubfolderDepth1: true)

        if scanHomeContainers {
            let containersDir = home.appendingPathComponent("Library/Containers", isDirectory: true)
            if let containerDirs = try? fm.contentsOfDirectory(
                at: containersDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for container in containerDirs {
                    let appSubdir = container.appendingPathComponent("Applications", isDirectory: true)
                    if fm.fileExists(atPath: appSubdir.path) {
                        collect(from: appSubdir, isUtility: false, allowSubfolderDepth1: false)
                    }
                }
            }
        }

        for folderPath in customFolders {
            let expanded = (folderPath as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded, isDirectory: true)
            collect(from: url, isUtility: false, allowSubfolderDepth1: true)
        }

        results.sort { lhs, rhs in
            lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return results
    }

    private func makeAppItem(
        url: URL,
        isUtility: Bool,
        seenResolvedPaths: inout Set<String>,
        seenIDs: inout Set<String>
    ) -> AppItem? {
        let resolvedURL = url.resolvingSymlinksInPath()
        let resolvedPath = resolvedURL.path
        guard FileManager.default.fileExists(atPath: resolvedPath) else { return nil }

        let filename = resolvedURL.lastPathComponent
        if filename == "PinchPad.app" {
            return nil
        }

        if seenResolvedPaths.contains(resolvedPath) {
            return nil
        }

        return autoreleasepool {
            let contentsPlist = resolvedURL.appendingPathComponent("Contents/Info.plist")
            let plistURL = FileManager.default.fileExists(atPath: contentsPlist.path)
                ? contentsPlist
                : resolvedURL.appendingPathComponent("Info.plist")
            let plist = NSDictionary(contentsOf: plistURL)
            let bundleID = plist?["CFBundleIdentifier"] as? String
            if bundleID == "com.local.pinchpad" {
                return nil
            }

            seenResolvedPaths.insert(resolvedPath)

            var id = (bundleID?.isEmpty == false ? bundleID! : resolvedPath)
            if seenIDs.contains(id) {
                id = resolvedPath
            }
            seenIDs.insert(id)

            let displayName = resolveDisplayName(plist: plist, url: resolvedURL)
            let category = plist?["LSApplicationCategoryType"] as? String
            let attrs = try? FileManager.default.attributesOfItem(atPath: resolvedPath)
            let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0

            return AppItem(
                id: id,
                name: displayName,
                path: resolvedPath,
                bundleID: bundleID,
                category: category,
                isUtility: isUtility,
                mtime: mtime
            )
        }
    }

    private func resolveDisplayName(plist: NSDictionary?, url: URL) -> String {
        let candidates: [Any?] = [
            plist?["CFBundleDisplayName"],
            plist?["CFBundleName"]
        ]
        for candidate in candidates {
            if let str = candidate as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return stripAppExtension(trimmed)
                }
            }
        }
        let fsName = FileManager.default.displayName(atPath: url.path)
        let trimmedFS = fsName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFS.isEmpty {
            return stripAppExtension(trimmedFS)
        }
        return stripAppExtension(url.lastPathComponent)
    }

    private func stripAppExtension(_ name: String) -> String {
        if name.hasSuffix(".app") {
            return String(name.dropLast(4))
        }
        return name
    }

    func startWatching(scanHomeContainers: Bool, customFolders: [String], onChange: @escaping ChangeHandler) {
        stopWatching()

        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var dirs: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true)
        ]

        if scanHomeContainers {
            let containersDir = home.appendingPathComponent("Library/Containers", isDirectory: true)
            if let containerDirs = try? fm.contentsOfDirectory(
                at: containersDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for container in containerDirs {
                    let appSubdir = container.appendingPathComponent("Applications", isDirectory: true)
                    if fm.fileExists(atPath: appSubdir.path) {
                        dirs.append(appSubdir)
                    }
                }
            }
        }

        for folderPath in customFolders {
            let expanded = (folderPath as NSString).expandingTildeInPath
            dirs.append(URL(fileURLWithPath: expanded, isDirectory: true))
        }

        for dir in dirs where fm.fileExists(atPath: dir.path) {
            let fd = open(dir.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            fileDescriptors.append(fd)

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .delete, .rename, .extend],
                queue: watchQueue
            )
            source.setEventHandler { [weak self] in
                guard let self else { return }
                self.debounceWorkItem?.cancel()
                let work = DispatchWorkItem {
                    DispatchQueue.main.async {
                        onChange()
                    }
                }
                self.debounceWorkItem = work
                self.watchQueue.asyncAfter(deadline: .now() + 1.0, execute: work)
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            watchers.append(source)
        }
    }

    func stopWatching() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        for source in watchers {
            source.cancel()
        }
        watchers.removeAll()
        fileDescriptors.removeAll()
    }
}
