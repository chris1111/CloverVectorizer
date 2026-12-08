import Foundation

/// Vector encoding of a bitmap as horizontal bands, each filled with a horizontal linearGradient
/// whose stops (colour + opacity) are placed adaptively (Douglas-Peucker on the row's colour curve).
/// Bands overlap by one band height: Clover's rasterizer caps a shape at ~98% opacity and blends
/// anti-aliased edges, so every pixel gets two layers; the per-layer opacity is pre-compensated
/// as a' = 1 - sqrt(1 - a).
struct EncodedSVG {
    var body: String
    var width: Double
    var height: Double
}

enum Fmt {
    /// Number with at most 2 decimals, trailing zeros removed (always '.' as separator).
    static func f(_ v: Double) -> String {
        var s = String(format: "%.2f", v)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        if s == "-0" || s.isEmpty { s = "0" }
        return s
    }

    /// Gradient stop offset: 5 decimals, so stops stay at pixel precision even across a 1821 wide background.
    static func off(_ v: Double) -> String {
        var s = String(format: "%.5f", max(0, min(1, v)))
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s.isEmpty ? "0" : s
    }

    static func hex(_ r: Double, _ g: Double, _ b: Double) -> String {
        func c(_ v: Double) -> Int { return Int(max(0, min(255, v)).rounded()) }
        return String(format: "#%02x%02x%02x", c(r), c(g), c(b))
    }
}

enum BandEncoder {
    /// `work` must be (bw*k) x (bh*k) pixels. Returns the SVG body in a bw x bh coordinate space.
    static func encode(_ work: RGBA, bw: Int, bh: Int, k: Int, tol: Double = 7, gid: String,
                       bandh: Double? = nil) -> EncodedSVG {
        let K = Double(k)
        let W = work.width
        let band = bandh ?? max(1.0, Double(bh) / 128.0)
        var defs = ""
        var rects = ""
        var n = 0
        var y = 0.0
        var A = [Double](repeating: 0, count: W)
        var col = [Double](repeating: 0, count: W * 3)

        while y < Double(bh) - 1e-6 {
            let y2 = min(Double(bh), y + band)
            let r0 = Int(y * K)
            let r1 = min(work.height, max(r0 + 1, Int((y2 * K).rounded())))
            let rowsN = Double(r1 - r0)

            // alpha-weighted mean colour and mean alpha per column
            var amax = 0.0
            for c in 0..<W {
                var sa = 0.0, sr = 0.0, sg = 0.0, sb = 0.0
                for r in r0..<r1 {
                    let i = work.index(c, r)
                    let a = work.px[i + 3] / 255
                    sa += a
                    sr += work.px[i] * a
                    sg += work.px[i + 1] * a
                    sb += work.px[i + 2] * a
                }
                A[c] = sa / rowsN
                if sa > 0 {
                    col[c * 3] = sr / sa
                    col[c * 3 + 1] = sg / sa
                    col[c * 3 + 2] = sb / sa
                } else {
                    col[c * 3] = 0; col[c * 3 + 1] = 0; col[c * 3 + 2] = 0
                }
                if A[c] > amax { amax = A[c] }
            }
            if amax < 0.004 { y = y2; continue }

            var first = -1, last = -1
            for c in 0..<W where A[c] > 0.002 {
                if first < 0 { first = c }
                last = c
            }
            let c0 = max(0, first - 1)
            let c1 = min(W, last + 2)
            let m = c1 - c0

            var xs = [Double](repeating: 0, count: m)
            var vals = [Double](repeating: 0, count: m * 4)   // r, g, b, alpha metric
            var ap = [Double](repeating: 0, count: m)
            var good = [Int]()
            for i in 0..<m {
                let c = c0 + i
                xs[i] = (Double(c) + 0.5) / K
                vals[i * 4] = col[c * 3]
                vals[i * 4 + 1] = col[c * 3 + 1]
                vals[i * 4 + 2] = col[c * 3 + 2]
                ap[i] = 1 - (max(0, min(1, 1 - A[c]))).squareRoot()
                vals[i * 4 + 3] = ap[i] * 255 * 1.5
                if A[c] > 0.002 { good.append(i) }
            }
            // colour of (almost) transparent columns: interpolate from neighbours (no dark fringes)
            if good.count < m && !good.isEmpty {
                var g = 0
                for i in 0..<m {
                    if A[c0 + i] > 0.002 { continue }
                    while g + 1 < good.count && good[g + 1] < i { g += 1 }
                    let lo = good[g] < i ? good[g] : -1
                    let hi: Int = {
                        for gi in g..<good.count where good[gi] > i { return good[gi] }
                        return -1
                    }()
                    for ch in 0..<3 {
                        let v: Double
                        if lo < 0 { v = vals[hi * 4 + ch] }
                        else if hi < 0 { v = vals[lo * 4 + ch] }
                        else {
                            let t = Double(i - lo) / Double(hi - lo)
                            v = vals[lo * 4 + ch] + (vals[hi * 4 + ch] - vals[lo * 4 + ch]) * t
                        }
                        vals[i * 4 + ch] = v
                    }
                }
            }

            let keep = simplify(xs, vals, tol)
            // nanosvg renders a gradient through a 256-entry colour table: wide bands are split into
            // segments of <= 128 units, so one table entry stays near one screen pixel (even on 4K).
            var segs: [(Int, Int)] = [(0, m - 1)]
            if xs[m - 1] - xs[0] > 160 {
                let step = max(1, 128 * k)
                var b = Array(stride(from: 0, to: m - 1, by: step))
                b.append(m - 1)
                segs = []
                for q in 0..<(b.count - 1) { segs.append((b[q], b[q + 1])) }
            }
            let kept = Set(keep)
            let yb = min(Double(bh), y2 + band)
            for seg in segs {
                let i0 = seg.0, i1 = seg.1
                var idx = [i0]
                if i1 > i0 {
                    for q in (i0 + 1)..<i1 where kept.contains(q) { idx.append(q) }
                    idx.append(i1)
                }
                let x0 = xs[i0]
                let span = max(xs[i1] - x0, 1e-3)
                var stops = ""
                for i in idx {
                    let off = Fmt.off((xs[i] - x0) / span)
                    let colour = Fmt.hex(vals[i * 4], vals[i * 4 + 1], vals[i * 4 + 2])
                    if ap[i] >= 0.995 {
                        stops += "<stop offset=\"\(off)\" stop-color=\"\(colour)\"/>"
                    } else {
                        stops += "<stop offset=\"\(off)\" stop-color=\"\(colour)\" stop-opacity=\"\(Fmt.f(ap[i]))\"/>"
                    }
                }
                let id = "\(gid)\(n)"
                defs += "<linearGradient id=\"\(id)\" x1=\"\(Fmt.f(x0))\" y1=\"0\" x2=\"\(Fmt.f(xs[i1]))\" y2=\"0\" gradientUnits=\"userSpaceOnUse\">\(stops)</linearGradient>"
                rects += "<rect x=\"\(Fmt.f(x0 - 0.5 / K))\" y=\"\(Fmt.f(y))\" width=\"\(Fmt.f(span + 1 / K))\" height=\"\(Fmt.f(yb - y))\" fill=\"url(#\(id))\"/>\n"
                n += 1
            }
            y = y2
        }
        return EncodedSVG(body: "<defs>\(defs)</defs>\n\(rects)", width: Double(bw), height: Double(bh))
    }

    /// Douglas-Peucker on a 4-channel curve; returns sorted indices to keep.
    static func simplify(_ xs: [Double], _ vals: [Double], _ tol: Double) -> [Int] {
        let n = xs.count
        if n <= 2 { return Array(0..<n) }
        var keep = Set<Int>([0, n - 1])
        var stack: [(Int, Int)] = [(0, n - 1)]
        while let seg = stack.popLast() {
            let i = seg.0, j = seg.1
            if j <= i + 1 { continue }
            var best = -1
            var bestErr = -1.0
            let dx = xs[j] - xs[i]
            for mIdx in (i + 1)..<j {
                let t = dx != 0 ? (xs[mIdx] - xs[i]) / dx : 0
                var e = 0.0
                for ch in 0..<4 {
                    let a = vals[i * 4 + ch], b = vals[j * 4 + ch]
                    e = max(e, abs(vals[mIdx * 4 + ch] - (a + (b - a) * t)))
                }
                if e > bestErr { bestErr = e; best = mIdx }
            }
            if bestErr > tol {
                keep.insert(best)
                stack.append((i, best))
                stack.append((best, j))
            }
        }
        return keep.sorted()
    }
}
