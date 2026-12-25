import Foundation

struct AppItem: Codable, Hashable {
    let id: String
    let name: String
    let path: String
    let bundleID: String?
    let category: String?
    let isUtility: Bool
    let mtime: TimeInterval
    let iconCacheKey: String

    enum CodingKeys: String, CodingKey {
        case id, name, path, bundleID, category, isUtility, mtime
    }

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
        self.iconCacheKey = Self.makeIconCacheKey(path: path, mtime: mtime)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        path = try c.decode(String.self, forKey: .path)
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        isUtility = try c.decode(Bool.self, forKey: .isUtility)
        mtime = try c.decode(TimeInterval.self, forKey: .mtime)
        iconCacheKey = Self.makeIconCacheKey(path: path, mtime: mtime)
    }

    private static func makeIconCacheKey(path: String, mtime: TimeInterval) -> String {
        let raw = "v3|\(path)|\(Int64(mtime))"
        var hash: UInt64 = 14695981039346656037
        for byte in raw.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "v3_%016llx", hash)
    }
}
