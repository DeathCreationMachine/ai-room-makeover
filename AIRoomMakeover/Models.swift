import Foundation
import SwiftUI

struct RoomType: Identifiable, Hashable {
    /// Canonical English name (state/storage/backend); display via
    /// `localizedName`.
    let name: String
    let symbol: String
    var id: String { name }
    var localizedName: String { L.catalog(name) }
}

struct DesignStyle: Identifiable, Hashable {
    let name: String
    let summary: String
    /// Flat swatch colors for the style preview card (no fake photos).
    let swatches: [Color]
    let symbol: String
    var id: String { name }
    var localizedName: String { L.catalog(name) }
    var localizedSummary: String { L.styleSummary(name) }
}

enum Catalog {
    static let roomTypes: [RoomType] = [
        RoomType(name: "Living room", symbol: "sofa"),
        RoomType(name: "Bedroom", symbol: "bed.double"),
        RoomType(name: "Kitchen", symbol: "fork.knife"),
        RoomType(name: "Bathroom", symbol: "shower"),
        RoomType(name: "Dining room", symbol: "table.furniture"),
        RoomType(name: "Home office", symbol: "deskclock"),
        RoomType(name: "Children's bedroom", symbol: "teddybear"),
        RoomType(name: "Studio apartment", symbol: "building"),
        RoomType(name: "Hallway", symbol: "door.left.hand.open"),
        RoomType(name: "Outdoor space", symbol: "leaf"),
        RoomType(name: "House exterior", symbol: "house"),
        RoomType(name: "Garden", symbol: "tree"),
        RoomType(name: "Balcony & terrace", symbol: "sun.max"),
    ]

    static let styles: [DesignStyle] = [
        DesignStyle(name: "Modern", summary: "Clean lines, low furniture, little ornament",
                    swatches: [Color(red: 0.92, green: 0.90, blue: 0.87), Color(red: 0.35, green: 0.34, blue: 0.33), Color(red: 0.65, green: 0.55, blue: 0.42)],
                    symbol: "rectangle.on.rectangle"),
        DesignStyle(name: "Minimalist", summary: "Only what earns its place",
                    swatches: [Color(red: 0.97, green: 0.96, blue: 0.94), Color(red: 0.85, green: 0.83, blue: 0.79), Color(red: 0.55, green: 0.52, blue: 0.48)],
                    symbol: "minus"),
        DesignStyle(name: "Scandinavian", summary: "Pale wood, white walls, soft textiles",
                    swatches: [Color(red: 0.95, green: 0.93, blue: 0.89), Color(red: 0.82, green: 0.71, blue: 0.55), Color(red: 0.62, green: 0.68, blue: 0.66)],
                    symbol: "sun.max"),
        DesignStyle(name: "Luxury", summary: "Marble, brass and deep, rich tones",
                    swatches: [Color(red: 0.23, green: 0.21, blue: 0.20), Color(red: 0.76, green: 0.62, blue: 0.38), Color(red: 0.93, green: 0.90, blue: 0.84)],
                    symbol: "crown"),
        DesignStyle(name: "Contemporary", summary: "Current shapes, calm contrast",
                    swatches: [Color(red: 0.88, green: 0.86, blue: 0.83), Color(red: 0.45, green: 0.48, blue: 0.50), Color(red: 0.70, green: 0.60, blue: 0.48)],
                    symbol: "circle.grid.2x2"),
        DesignStyle(name: "Industrial", summary: "Steel, brick and worn leather",
                    swatches: [Color(red: 0.42, green: 0.40, blue: 0.39), Color(red: 0.55, green: 0.36, blue: 0.28), Color(red: 0.75, green: 0.70, blue: 0.64)],
                    symbol: "gearshape"),
        DesignStyle(name: "Bohemian", summary: "Pattern, plants and collected pieces",
                    swatches: [Color(red: 0.78, green: 0.55, blue: 0.38), Color(red: 0.55, green: 0.60, blue: 0.45), Color(red: 0.93, green: 0.85, blue: 0.72)],
                    symbol: "leaf"),
        DesignStyle(name: "Japandi", summary: "Japanese calm meets Scandinavian wood",
                    swatches: [Color(red: 0.90, green: 0.85, blue: 0.76), Color(red: 0.60, green: 0.50, blue: 0.39), Color(red: 0.38, green: 0.36, blue: 0.33)],
                    symbol: "circle"),
        DesignStyle(name: "Classic", summary: "Symmetry, moulding and tailored fabric",
                    swatches: [Color(red: 0.94, green: 0.91, blue: 0.85), Color(red: 0.52, green: 0.55, blue: 0.58), Color(red: 0.68, green: 0.58, blue: 0.44)],
                    symbol: "building.columns"),
        DesignStyle(name: "Traditional", summary: "Warm wood and familiar, formal shapes",
                    swatches: [Color(red: 0.60, green: 0.44, blue: 0.32), Color(red: 0.88, green: 0.82, blue: 0.72), Color(red: 0.45, green: 0.38, blue: 0.33)],
                    symbol: "house"),
        DesignStyle(name: "Mediterranean", summary: "Plaster, terracotta and arched light",
                    swatches: [Color(red: 0.95, green: 0.90, blue: 0.82), Color(red: 0.76, green: 0.47, blue: 0.33), Color(red: 0.45, green: 0.58, blue: 0.62)],
                    symbol: "sun.horizon"),
        DesignStyle(name: "Rustic", summary: "Rough timber, stone and linen",
                    swatches: [Color(red: 0.55, green: 0.42, blue: 0.31), Color(red: 0.85, green: 0.79, blue: 0.68), Color(red: 0.50, green: 0.52, blue: 0.45)],
                    symbol: "tree"),
        DesignStyle(name: "Farmhouse", summary: "Shiplap, apron sinks and checked cotton",
                    swatches: [Color(red: 0.94, green: 0.92, blue: 0.88), Color(red: 0.65, green: 0.55, blue: 0.43), Color(red: 0.58, green: 0.63, blue: 0.58)],
                    symbol: "sunrise"),
        DesignStyle(name: "Mid-century modern", summary: "Tapered legs and warm teak",
                    swatches: [Color(red: 0.72, green: 0.52, blue: 0.34), Color(red: 0.85, green: 0.72, blue: 0.45), Color(red: 0.42, green: 0.52, blue: 0.50)],
                    symbol: "chair"),
        DesignStyle(name: "Art Deco", summary: "Geometry, velvet and polished metal",
                    swatches: [Color(red: 0.20, green: 0.28, blue: 0.30), Color(red: 0.78, green: 0.64, blue: 0.40), Color(red: 0.92, green: 0.88, blue: 0.80)],
                    symbol: "diamond"),
        DesignStyle(name: "Majlis", summary: "Low perimeter seating, layered cushions, brass lanterns",
                    swatches: [Color(red: 0.93, green: 0.88, blue: 0.78), Color(red: 0.55, green: 0.30, blue: 0.24), Color(red: 0.76, green: 0.62, blue: 0.38)],
                    symbol: "sofa"),
        DesignStyle(name: "Arabic", summary: "Arched niches, carved screens, geometric tile",
                    swatches: [Color(red: 0.94, green: 0.89, blue: 0.79), Color(red: 0.38, green: 0.50, blue: 0.52), Color(red: 0.70, green: 0.52, blue: 0.33)],
                    symbol: "archwindow.open"),
        DesignStyle(name: "Moroccan", summary: "Zellige tile, lanterns and jewel tones",
                    swatches: [Color(red: 0.25, green: 0.42, blue: 0.45), Color(red: 0.62, green: 0.28, blue: 0.30), Color(red: 0.92, green: 0.85, blue: 0.70)],
                    symbol: "lamp.desk"),
        DesignStyle(name: "Andalusian", summary: "Whitewash, horseshoe arches, glazed tile",
                    swatches: [Color(red: 0.96, green: 0.94, blue: 0.89), Color(red: 0.45, green: 0.58, blue: 0.62), Color(red: 0.68, green: 0.50, blue: 0.36)],
                    symbol: "building.columns"),
    ]

    static let palettes = ["Warm neutrals", "Cream and oak", "Soft gray", "Earthy tones",
                           "Black and white", "Sage and linen", "Terracotta", "Navy and brass"]
    static let lighting = ["Bright daylight", "Warm evening", "Soft and calm", "Dramatic contrast"]
    static let furniture = ["Comfortable and practical", "Sleek and low-profile", "Classic shapes",
                            "Curved and soft", "Natural wood"]
    static let decorLevels = ["Lightly styled", "Balanced", "Richly layered"]
    static let moods = ["Calm", "Welcoming", "Elegant", "Fresh", "Cozy"]
    static let intensities = ["Refresh", "Redesign", "Transform"]
}

/// One saved redesign. Images live as files in the app container;
/// this record holds only names and metadata.
struct DesignProject: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var roomType: String
    var style: String
    var createdAt: Date
    var originalFile: String
    var resultFile: String
}

struct CreditState: Decodable, Equatable {
    var balance: Int
    var available: Int
    var premium: Bool
    var premiumUntil: String?
}
