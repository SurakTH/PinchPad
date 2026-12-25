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

    init(pages: [PageItem] = [], hiddenAppIDs: Set<String> = []) {
        self.pages = pages
        self.hiddenAppIDs = hiddenAppIDs
    }
}
