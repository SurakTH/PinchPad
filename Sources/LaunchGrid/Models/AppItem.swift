import Foundation

struct AppItem: Codable, Hashable {
    let id: String
    let name: String
    let path: String
    let bundleID: String?
    let category: String?
    let isUtility: Bool
    let mtime: TimeInterval

    init(
        id: String,
        name: String,
        path: String,
        bundleID: String?,
        category: String? = nil,
        isUtility: Bool,
        mtime: TimeInterval
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.bundleID = bundleID
        self.category = category
        self.isUtility = isUtility
        self.mtime = mtime
    }
}
