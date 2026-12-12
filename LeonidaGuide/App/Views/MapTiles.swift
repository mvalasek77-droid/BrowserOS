import UIKit

/// The map artwork at full resolution, cut into a grid of JPEG tiles
/// (`Resources/MapTiles/LeonidaMap-r{row}-c{column}.jpg`, written by
/// `Scripts/render_map.py`). Tiles are decoded on demand and the recently
/// used ones kept, so zooming in never loads the whole 6000 px drawing.
@MainActor
enum MapTiles {
    static let columns = 8
    static let rows = 10
    /// Pixel width of the `LeonidaMap` asset drawn underneath the tiles.
    static let baseWidth: CGFloat = 2400

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 40
        return cache
    }()

    static func image(row: Int, column: Int) -> UIImage? {
        let name = "LeonidaMap-r\(row)-c\(column)"
        if let cached = cache.object(forKey: name as NSString) { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        let decoded = image.preparingForDisplay() ?? image
        cache.setObject(decoded, forKey: name as NSString)
        return decoded
    }

    /// Indices of the tiles that span `lower ..< upper` (unit coordinates).
    nonisolated static func range(_ lower: CGFloat, _ upper: CGFloat, count: Int) -> ClosedRange<Int> {
        let first = min(max(Int((lower * CGFloat(count)).rounded(.down)), 0), count - 1)
        let last = min(max(Int((upper * CGFloat(count)).rounded(.up)) - 1, first), count - 1)
        return first...last
    }
}
