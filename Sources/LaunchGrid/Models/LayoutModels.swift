import Foundation

struct FolderItem: Codable, Hashable {
    let id: String
    var name: String
    var appIDs: [String]
}

enum GridEntry: Codable, Hashable {
    case app(String)
    case folder(FolderItem)

    var stableID: String {
        switch self {
        case .app(let id):
            return "app:\(id)"
        case .folder(let folder):
            return "folder:\(folder.id)"
        }
    }
}

struct PageItem: Codable, Hashable {
    var entries: [GridEntry]
}

struct LayoutState: Codable {
    var pages: [PageItem]
    var hiddenAppIDs: Set<String>
    var lastPageIndex: Int

    enum CodingKeys: String, CodingKey {
        case pages
        case hiddenAppIDs
        case lastPageIndex
    }

    init(pages: [PageItem] = [], hiddenAppIDs: Set<String> = [], lastPageIndex: Int = 0) {
        self.pages = pages
        self.hiddenAppIDs = hiddenAppIDs
        self.lastPageIndex = lastPageIndex
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pages = try c.decodeIfPresent([PageItem].self, forKey: .pages) ?? []
        hiddenAppIDs = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenAppIDs) ?? []
        lastPageIndex = try c.decodeIfPresent(Int.self, forKey: .lastPageIndex) ?? 0
    }
}
