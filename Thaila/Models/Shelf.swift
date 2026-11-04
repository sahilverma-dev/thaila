import Foundation

struct Shelf: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var items: [ShelfItem]
    let createdAt: Date
    var isCustomSaved: Bool

    init(
        id: UUID = UUID(),
        name: String,
        items: [ShelfItem] = [],
        createdAt: Date = Date(),
        isCustomSaved: Bool = false
    ) {
        self.id = id
        self.name = name
        self.items = items
        self.createdAt = createdAt
        self.isCustomSaved = isCustomSaved
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case items
        case createdAt
        case isCustomSaved
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        items = try container.decode([ShelfItem].self, forKey: .items)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        isCustomSaved = try container.decodeIfPresent(Bool.self, forKey: .isCustomSaved) ?? false
    }
}
