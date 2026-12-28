import Foundation
import Metal

// This game's atlas is made on the graphics card; the exporter wants it under the names the other games use.
extension Atlas {
    static func build() -> Atlas {
        let atlas = Atlas(device: MTLCreateSystemDefaultDevice()!)!
        // The old title picture, which the game no longer shows, would be most of the download.
        if let old = atlas.entries.removeValue(forKey: "hires_title_art")?.px {
            for y in Int(old.minY)..<Int(old.maxY) {
                for i in (y * atlas.width + Int(old.minX)) * 4..<(y * atlas.width + Int(old.maxX)) * 4 { atlas.buf[i] = 0 }
            }
        }
        atlas.entries[""] = nil        // the last letter drawn
        return atlas
    }
    var pixels: [UInt8] { buf }
    var rects: [String: AtlasRect] { entries }
}
extension AtlasRect { var pixelSize: CGSize { px.size } }
extension FontStyle { var rawValue: Int { Self.allCases.firstIndex(of: self)! } }
