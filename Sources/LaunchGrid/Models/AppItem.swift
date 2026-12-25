import Foundation

struct AppItem: Codable, Hashable {
    let id: String
    let name: String
    let path: String
    let bundleID: String?
    let isUtility: Bool
    let isPlayCover: Bool
    let mtime: TimeInterval
}
