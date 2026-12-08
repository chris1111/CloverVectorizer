import Foundation
import CoreGraphics
import ImageIO

/// Straight-alpha RGBA image, 4 Doubles per pixel (0...255), top row first.
final class RGBA {
    let width: Int
    let height: Int
    var px: [Double]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        self.px = [Double](repeating: 0, count: width * height * 4)
    }

    @inline(__always) func index(_ x: Int, _ y: Int) -> Int {
        return (y * width + x) * 4
    }

    /// Copy of rows [y0, y0+h).
    func rows(_ y0: Int, _ h: Int) -> RGBA {
        let out = RGBA(width: width, height: h)
        for y in 0..<h {
            let s = index(0, y0 + y)
            let d = out.index(0, y)
            for i in 0..<(width * 4) { out.px[d + i] = px[s + i] }
        }
        return out
    }
}

enum ImageKit {
    static let sRGB: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func loadCGImage(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // .icns (and some TIFF) files hold several sizes: take the largest one
        var best: CGImage? = nil
        for i in 0..<max(1, CGImageSourceGetCount(src)) {
            if let img = CGImageSourceCreateImageAtIndex(src, i, nil),
               best == nil || img.width * img.height > best!.width * best!.height {
                best = img
            }
        }
        return best
    }

    static func newContext(_ w: Int, _ h: Int) -> CGContext? {
        return CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                         space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Reads a premultiplied RGBA8 bitmap context into a straight-alpha image.
    static func read(_ ctx: CGContext) -> RGBA {
        let w = ctx.width, h = ctx.height, bpr = ctx.bytesPerRow
        let img = RGBA(width: w, height: h)
        guard let base = ctx.data else { return img }
        let p = base.bindMemory(to: UInt8.self, capacity: bpr * h)
        for y in 0..<h {
            for x in 0..<w {
                let s = y * bpr + x * 4
                let d = img.index(x, y)
                let a = Double(p[s + 3])
                img.px[d + 3] = a
                if a > 0 {
                    for c in 0..<3 { img.px[d + c] = min(255, Double(p[s + c]) * 255 / a) }
                }
            }
        }
        return img
    }

    /// Draws `cg` scaled to w x h with high-quality interpolation.
    static func render(_ cg: CGImage, _ w: Int, _ h: Int) -> RGBA? {
        guard w > 0, h > 0, let ctx = newContext(w, h) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return read(ctx)
    }

    static func makeCGImage(_ img: RGBA) -> CGImage? {
        guard let ctx = newContext(img.width, img.height), let base = ctx.data else { return nil }
        let bpr = ctx.bytesPerRow
        let p = base.bindMemory(to: UInt8.self, capacity: bpr * img.height)
        for y in 0..<img.height {
            for x in 0..<img.width {
                let s = y * bpr + x * 4
                let d = img.index(x, y)
                let a = max(0, min(255, img.px[d + 3]))
                p[s + 3] = UInt8(a.rounded())
                for c in 0..<3 {
                    let v = max(0, min(255, img.px[d + c])) * a / 255
                    p[s + c] = UInt8(v.rounded())
                }
            }
        }
        return ctx.makeImage()
    }

    static func resize(_ img: RGBA, _ w: Int, _ h: Int) -> RGBA? {
        if img.width == w && img.height == h { return img }
        guard let cg = makeCGImage(img) else { return nil }
        return render(cg, w, h)
    }

    static func load(_ url: URL) -> RGBA? {
        guard let cg = loadCGImage(url) else { return nil }
        return render(cg, cg.width, cg.height)
    }
}
