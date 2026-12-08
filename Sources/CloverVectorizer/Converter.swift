import Foundation
import CoreGraphics

enum ConvertError: LocalizedError {
    case noPlist(String)
    case badPlist
    case noTemplate
    case missingResource(String)
    case badImage(String)
    case write(String)

    var errorDescription: String? {
        switch self {
        case .noPlist(let p): return "No theme.plist found in \(p)"
        case .badPlist: return "theme.plist could not be read"
        case .noTemplate: return "template.svg is missing from the app bundle"
        case .missingResource(let r): return "Missing app resource: \(r)"
        case .badImage(let p): return "Could not read the image \(p)"
        case .write(let m): return "Could not write the theme: \(m)"
        }
    }
}

enum BackgroundChoice {
    case theme              // classic theme's own background
    case builtIn(String)    // Resources/Backgrounds/<name>.svgfrag
    case image(URL)         // user image, scaled to fill
}

struct BuildOptions {
    var iconStyle: String? = nil       // nil = keep the classic theme's icons
    var wallpaper = true               // macOS icons show their wallpaper (style "-wallpaper" set)
    var fontFamily = "RobotoCondensed-Regular"   // Resources/Fonts/<name>.svgfont (embedded SVG font)
    var textHex = "#ffffff"            // one colour for all texts (message, menus, help)
    var textOpacity = 1.0
    var bannerHex = "#f2f4f7"          // "Clover" text of the built-in banner
    var bannerOpacity = 1.0
    var selectionBig: String? = nil    // icons selection; nil = keep the classic theme's one
    var selectionSmall: String? = nil  // tools selection; nil = keep the classic theme's one
    var accentHex = "#5ac8fa"
    var background: BackgroundChoice = .theme
    var themeName = "MyCloverTheme"
    var tint: (Double, Double, Double)? = nil
}

/// Built-in vector resources (generated and checked with Clover's nanosvg, see Resources/).
enum Assets {
    static let styles = [("tahoe", "Tahoe"), ("disk", "Disk"), ("disk-grey", "Disk grey"), ("square", "Square"), ("round", "Round")]
    static let selections = [("glass", "Glass"), ("glow", "Glow"), ("outline", "Outline"), ("accent", "Accent"),
                             ("indicator", "Indicator")]
    static let backgrounds = [("midnight", "Midnight"), ("graphite", "Graphite"), ("aurora", "Aurora"), ("ocean", "Ocean")]
    static let fonts = [("RobotoCondensed-Regular", "Roboto Condensed"), ("Inter-Regular", "Inter"), ("Roboto-Regular", "Roboto"),
                        ("OpenSans-Regular", "Open Sans"), ("Montserrat-Regular", "Montserrat"), ("FiraSans-Regular", "Fira Sans"),
                        ("DMSans-Regular", "DM Sans"), ("SourceSans3-Regular", "Source Sans 3")]

    static var root: URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let r = Bundle.main.resourceURL { candidates.append(r) }
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        candidates.append(exe.appendingPathComponent("../Resources"))
        candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources"))
        for c in candidates where fm.fileExists(atPath: c.appendingPathComponent("Styles").path) {
            return c.standardizedFileURL
        }
        return nil
    }

    static func url(_ rel: String) -> URL? {
        guard let r = root else { return nil }
        let u = r.appendingPathComponent(rel)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    static func text(_ rel: String) -> String? {
        guard let u = url(rel) else { return nil }
        return try? String(contentsOf: u, encoding: .utf8)
    }
}

/// What the app shows after a classic theme is dropped.
struct ThemeInfo {
    let url: URL
    let name: String
    let latestID: String?      // newest macOS icon the theme has (os_tahoe if present)
    let latestURL: URL?
    let osCount: Int
}

/// Builds a vector theme.svg, either from a classic (PNG/ICNS) Clover theme folder or from the app's
/// built-in template. Design canvas 1821x1024: at a 1024 px high screen Clover uses scale 1, so icons
/// keep their classic size. The visible part of the SVG is laid out like a boot screen (preview for
/// browsers); everything else sits in a hidden group (Clover parses hidden groups too).
final class Converter {
    static let VW = 1821, VH = 1024

    static let osIDs = ["os_mac", "os_tiger", "os_leo", "os_snow", "os_lion", "os_cougar", "os_mav", "os_yos", "os_cap",
                        "os_sierra", "os_hsierra", "os_moja", "os_cata", "os_bigsur", "os_monterey", "os_ventura",
                        "os_sonoma", "os_sequoia", "os_tahoe", "os_linux", "os_ubuntu", "os_suse", "os_freebsd",
                        "os_freedos", "os_win", "os_vista", "os_unknown", "os_clover", "os_arch", "os_alt"]
    static let smallIDs = ["tool_shell", "func_clover", "func_options", "func_about", "func_reset", "func_shutdown",
                           "func_help", "func_secureboot", "func_secureboot_config", "tool_part", "tool_rescue"]
    static let volIDs = ["vol_internal", "vol_external", "vol_optical", "vol_firewire", "vol_clover", "vol_internal_hfs",
                         "vol_internal_apfs", "vol_internal_ntfs", "vol_internal_ext3", "vol_recovery"]
    static let previewOS = ["os_win", "os_hsierra", "os_mav", "os_monterey", "os_ventura", "os_sonoma", "os_sequoia",
                            "os_tahoe", "os_bigsur", "os_mac", "os_linux", "os_unknown"]
    static let latestOrder = ["os_tahoe", "os_sequoia", "os_sonoma", "os_ventura", "os_monterey", "os_bigsur",
                              "os_cata", "os_moja", "os_hsierra", "os_sierra", "os_mac"]

    let themeURL: URL?
    let outputParent: URL
    let options: BuildOptions
    var log: [String] = []
    private(set) var outputFile: URL? = nil

    init(themeURL: URL?, outputParent: URL, options: BuildOptions) {
        self.themeURL = themeURL
        self.outputParent = outputParent
        self.options = options
    }

    // MARK: helpers

    static func find(_ dir: URL, _ name: String?) -> URL? {
        guard let name = name, !name.isEmpty,
              let items = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return nil }
        for item in items where item.lowercased() == name.lowercased() {
            return dir.appendingPathComponent(item)
        }
        return nil
    }

    static func iconFile(_ iconsDir: URL, _ id: String) -> URL? {
        return find(iconsDir, id + ".png") ?? find(iconsDir, id + ".icns")
    }

    static func int(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String {
            let t = s.trimmingCharacters(in: .whitespaces).lowercased()
            if t.hasPrefix("0x") { return Int(t.dropFirst(2), radix: 16) }
            return Int(t)
        }
        return nil
    }

    static func bool(_ v: Any?) -> Bool {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String { return ["true", "yes", "1"].contains(s.lowercased()) }
        return false
    }

    static func xmlEscape(_ s: String) -> String {
        return s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    /// File-name safe theme name (letters, digits, space, - _ .)
    static func safeName(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_."))
        let cleaned = String(s.unicodeScalars.filter { allowed.contains($0) }).trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "MyCloverTheme" : cleaned
    }

    static func loadPlist(_ themeURL: URL) throws -> [String: Any] {
        guard let plistURL = find(themeURL, "theme.plist") else { throw ConvertError.noPlist(themeURL.path) }
        guard let data = try? Data(contentsOf: plistURL),
              let root = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        else { throw ConvertError.badPlist }
        return root
    }

    /// Quick look at a classic theme: name and newest macOS icon.
    static func analyze(_ url: URL) throws -> ThemeInfo {
        _ = try loadPlist(url)
        let iconsDir = find(url, "icons") ?? url
        let osCount = osIDs.filter { iconFile(iconsDir, $0) != nil }.count
        for id in latestOrder {
            if let u = iconFile(iconsDir, id) {
                return ThemeInfo(url: url, name: url.lastPathComponent, latestID: id, latestURL: u, osCount: osCount)
            }
        }
        return ThemeInfo(url: url, name: url.lastPathComponent, latestID: nil, latestURL: nil, osCount: osCount)
    }

    /// Glows and greys -> tint colour, black stays black; coloured pixels are kept (blended by saturation).
    func applyTint(_ img: RGBA) -> RGBA {
        guard let t = options.tint else { return img }
        let c = [t.0, t.1, t.2]
        let stops: [(Double, [Double])] = [
            (0.0, [0, 0, 0]),
            (0.10, c.map { $0 * 0.12 }),
            (0.28, c.map { $0 * 0.85 }),
            (0.60, c),
            (1.0, c.map { $0 + (255 - $0) * 0.35 })
        ]
        let out = RGBA(width: img.width, height: img.height)
        for p in stride(from: 0, to: img.px.count, by: 4) {
            let r = img.px[p], g = img.px[p + 1], b = img.px[p + 2]
            let L = (r * 0.299 + g * 0.587 + b * 0.114) / 255
            var mapped = [0.0, 0.0, 0.0]
            for s in 0..<(stops.count - 1) {
                let (t0, c0) = stops[s], (t1, c1) = stops[s + 1]
                if L >= t0 && L <= t1 {
                    let f = (L - t0) / (t1 - t0)
                    mapped = [c0[0] * (1 - f) + c1[0] * f, c0[1] * (1 - f) + c1[1] * f, c0[2] * (1 - f) + c1[2] * f]
                    break
                }
            }
            let sat = max(r, g, b) - min(r, g, b)
            let w = max(0, min(1, 1 - (sat - 10) / 50))
            out.px[p] = mapped[0] * w + r * (1 - w)
            out.px[p + 1] = mapped[1] * w + g * (1 - w)
            out.px[p + 2] = mapped[2] * w + b * (1 - w)
            out.px[p + 3] = img.px[p + 3]
        }
        return out
    }

    /// Encodes `img` into a box of bw x bh units (work resolution = k pixels per unit).
    func encode(_ img: RGBA, _ bw: Int, _ bh: Int, gid: String, k: Int = 4, tol: Double = 7, bandh: Double? = nil) -> EncodedSVG {
        let work = ImageKit.resize(img, bw * k, bh * k) ?? img
        return BandEncoder.encode(work, bw: bw, bh: bh, k: k, tol: tol, gid: gid, bandh: bandh)
    }

    /// `shrink` < 1 draws the picture smaller, centred at the top of its box (room for the indicator below).
    func group(_ id: String, _ e: EncodedSVG, _ boxW: Double, _ boxH: Double, _ x: Double, _ y: Double,
               shrink: Double = 1) -> String {
        let f = Fmt.f
        let sx = boxW / e.width * shrink
        let dx = boxW * (1 - shrink) / 2
        return "<g id=\"\(id)\" transform=\"translate(\(f(x)) \(f(y)))\">"
            + "<rect visibility=\"hidden\" id=\"BoundingRect_\(id)\" x=\"0\" y=\"0\" width=\"\(f(boxW))\" height=\"\(f(boxH))\" fill=\"none\"/>"
            + (shrink < 1 ? "<rect x=\"0\" y=\"0\" width=\"\(f(boxW))\" height=\"\(f(boxH))\" fill=\"#000000\" fill-opacity=\"0\"/>" : "")
            + "<g transform=\"translate(\(f(dx)) 0) scale(\(String(format: "%.5g", sx)))\">"
            + "<rect x=\"0\" y=\"0\" width=\"\(f(e.width))\" height=\"\(f(e.height))\" fill=\"#000000\" fill-opacity=\"0\"/>"
            + e.body + "</g></g>\n"
    }

    /// Wraps a built-in fragment (content of a group, BoundingRect id = BoundingRect_ID) as group `id`.
    func fragGroup(_ id: String, _ frag: String, _ x: Double, _ y: Double, shrink: Double = 1, box: Double = 128) -> String {
        let f = Fmt.f
        var body = frag.replacingOccurrences(of: "BoundingRect_ID", with: "BoundingRect_" + id)
        if shrink < 1, let end = body.range(of: "/>") {
            // keep the BoundingRect (first element) outside the scaled group
            let head = String(body[..<end.upperBound])
            let rest = String(body[end.upperBound...])
            // a transparent full-box rect keeps the box size for Clover
            body = head + "<rect x=\"0\" y=\"0\" width=\"\(f(box))\" height=\"\(f(box))\" fill=\"#000000\" fill-opacity=\"0\"/>"
                + "<g transform=\"translate(\(f(box * (1 - shrink) / 2)) 0) scale(\(String(format: "%.5g", shrink)))\">" + rest + "</g>"
        }
        return "<g id=\"\(id)\" transform=\"translate(\(f(x)) \(f(y)))\">" + body + "</g>\n"
    }

    /// With the indicator selection the OS icons (and their badges) are drawn at 86 % at the top of
    /// their 128 box, leaving room for the round arrow under them.
    static let indicatorShrink = 0.86

    /// Largest accepted background image once encoded (bytes): a dropped image above it is refused.
    static let backgroundLimit = 4 * 1_048_576

    /// Encodes a background image the way the build does and returns its SVG size in bytes
    /// (nil if the image cannot be read). Used to accept or refuse a dropped background.
    static func backgroundSize(_ url: URL) -> Int? {
        guard let cg = ImageKit.loadCGImage(url), let canvas = Converter.coverCanvas(cg) else { return nil }
        return BandEncoder.encode(canvas, bw: VW, bh: VH, k: 1, tol: 6, gid: "cv_bg_", bandh: 2).body.utf8.count
    }

    func frag(_ rel: String) throws -> String {
        guard let t = Assets.text(rel) else { throw ConvertError.missingResource(rel) }
        return t
    }

    /// Background group from a composed 1821x1024 canvas (solid colour when uniform).
    func backgroundGroup(_ canvas: RGBA, _ what: String) -> String {
        let VW = Converter.VW, VH = Converter.VH
        var lo = [255.0, 255.0, 255.0], hi = [0.0, 0.0, 0.0], sum = [0.0, 0.0, 0.0]
        for p in stride(from: 0, to: canvas.px.count, by: 4) {
            for c in 0..<3 {
                let v = canvas.px[p + c]
                lo[c] = min(lo[c], v); hi[c] = max(hi[c], v); sum[c] += v
            }
        }
        let spread = max(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2])
        let head = "<g id=\"Background\"><rect visibility=\"hidden\" id=\"BoundingRect_Background\" x=\"0\" y=\"0\" width=\"\(VW)\" height=\"\(VH)\" fill=\"none\"/>"
        if spread < 4 {
            let count = Double(VW * VH)
            let colour = Fmt.hex(sum[0] / count, sum[1] / count, sum[2] / count)
            log.append("Background: solid \(colour)")
            return head + "<rect x=\"0\" y=\"0\" width=\"\(VW)\" height=\"\(VH)\" fill=\"\(colour)\"/></g>\n"
        }
        let e = BandEncoder.encode(canvas, bw: VW, bh: VH, k: 1, tol: 6, gid: "cv_bg_", bandh: 2)
        log.append("Background: \(what) (\(e.body.utf8.count / 1024) KB)")
        return head + e.body + "</g>\n"
    }

    /// Image scaled to fill the whole canvas (aspect kept, centred, overflow cropped).
    static func coverCanvas(_ cg: CGImage) -> RGBA? {
        let VW = Converter.VW, VH = Converter.VH
        guard let ctx = ImageKit.newContext(VW, VH) else { return nil }
        ctx.interpolationQuality = .high
        let s = max(Double(VW) / Double(cg.width), Double(VH) / Double(cg.height))
        let w = Double(cg.width) * s, h = Double(cg.height) * s
        ctx.draw(cg, in: CGRect(x: (Double(VW) - w) / 2, y: (Double(VH) - h) / 2, width: w, height: h))
        return ImageKit.read(ctx)
    }

    // MARK: conversion

    func run() throws -> [String] {
        let VW = Converter.VW, VH = Converter.VH
        let name = themeURL?.lastPathComponent ?? Converter.safeName(options.themeName)
        var root: [String: Any] = [:]
        if let tu = themeURL { root = try Converter.loadPlist(tu) }
        let th = root["Theme"] as? [String: Any] ?? [:]
        let iconsDir: URL? = themeURL.map { Converter.find($0, "icons") ?? $0 }
        let style = options.iconStyle
        var vis = "", hid = ""
        log.append(themeURL != nil ? "Theme: \(name)" : "Template theme: \(name)")

        // Background
        switch options.background {
        case .builtIn(let bgName):
            let f = try frag("Backgrounds/\(bgName).svgfrag").replacingOccurrences(of: "{{BGID}}", with: bgName)
            vis += fragGroup("Background", f, 0, 0)
            log.append("Background: \(bgName) (vector)")
        case .image(let u):
            guard let cg = ImageKit.loadCGImage(u), let canvas = Converter.coverCanvas(cg) else { throw ConvertError.badImage(u.path) }
            vis += backgroundGroup(canvas, "image \(u.lastPathComponent)")
        case .theme:
            var done = false
            if let tu = themeURL, let bg = th["Background"] as? [String: Any],
               let bgURL = Converter.find(tu, bg["Path"] as? String),
               let cg = ImageKit.loadCGImage(bgURL),
               let ctx = ImageKit.newContext(VW, VH) {
                ctx.interpolationQuality = .high
                ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: VW, height: VH))
                let w = cg.width, h = cg.height
                let type = (bg["Type"] as? String ?? "Crop").lowercased()
                var canvas: RGBA
                if type == "tile" {
                    // tiles start at the canvas origin (no seam on a 16:9 screen)
                    var yy = 0
                    while yy < VH {
                        var xx = 0
                        while xx < VW {
                            ctx.draw(cg, in: CGRect(x: xx, y: VH - yy - h, width: w, height: h))
                            xx += w
                        }
                        yy += h
                    }
                    canvas = ImageKit.read(ctx)
                } else if type == "scale" || w >= VW || h >= VH {
                    canvas = Converter.coverCanvas(cg) ?? ImageKit.read(ctx)
                } else {
                    ctx.draw(cg, in: CGRect(x: (VW - w) / 2, y: VH - (VH - h) / 2 - h, width: w, height: h))
                    canvas = ImageKit.read(ctx)
                }
                vis += backgroundGroup(canvas, "image (\(type))")
                done = true
            }
            if !done {
                vis += "<g id=\"Background\"><rect visibility=\"hidden\" id=\"BoundingRect_Background\" x=\"0\" y=\"0\" width=\"\(VW)\" height=\"\(VH)\" fill=\"none\"/><rect x=\"0\" y=\"0\" width=\"\(VW)\" height=\"\(VH)\" fill=\"#000000\"/></g>\n"
                log.append("Background: none -> black")
            }
        }

        // Banner: classic default placement = centred, bottom edge on (1024 - LayoutHeight 376) / 2
        let banHeight = (VH - 376) / 2
        if let tu = themeURL {
            var bannerName: String? = th["Banner"] as? String
            if let d = th["Banner"] as? [String: Any] { bannerName = d["Path"] as? String }
            if let u = Converter.find(tu, bannerName), var img = ImageKit.load(u) {
                img = applyTint(img)
                if img.height > banHeight { img = img.rows(0, banHeight) }
                let w = img.width, h = img.height
                let e = encode(img, w, h, gid: "cv_bn_", k: 2)
                vis += group("Banner", e, Double(w), Double(h), Double((VW - w) / 2), Double(banHeight - h))
                log.append("Banner: \(w)x\(h)")
            }
        } else {
            let banner = try frag("Banner/clover.svgfrag")
                .replacingOccurrences(of: "{{BANNERCOL}}", with: options.bannerHex)
                .replacingOccurrences(of: "{{BANNEROP}}", with: String(format: "%.2f", max(0, min(1, options.bannerOpacity))))
            vis += fragGroup("Banner", banner, Double(VW - 400) / 2, Double(banHeight - 96))
            log.append("Banner: Clover (vector)")
        }

        // Selection
        let sel = th["Selection"] as? [String: Any] ?? [:]
        let bigKind = options.selectionBig ?? (themeURL == nil ? "glass" : nil)
        let smallKind = options.selectionSmall ?? (themeURL == nil ? "glass" : nil)
        var selW = 144
        var selBigGroup: ((Double, Double) -> String)? = nil
        var selSmallGroup: ((Double, Double) -> String)? = nil
        var sw = 64
        let accent = options.accentHex
        if let kind = bigKind {
            let big = try frag("Selections/\(kind)/selection_big.svgfrag").replacingOccurrences(of: "{{ACCENT}}", with: accent)
            selBigGroup = { x, y in self.fragGroup("selection_big", big, x, y) }
            log.append("Icons selection: \(kind)")
        }
        if let kind = smallKind {
            let small = try frag("Selections/\(kind)/selection_small.svgfrag").replacingOccurrences(of: "{{ACCENT}}", with: accent)
            selSmallGroup = { x, y in self.fragGroup("selection_small", small, x, y) }
            log.append("Tools selection: \(kind)")
        }
        if let tu = themeURL {
            if bigKind == nil, let u = Converter.find(tu, (sel["Big"] as? String) ?? "selection_big.png"), let raw = ImageKit.load(u) {
                let img = applyTint(raw)
                selW = img.width
                let box = Double(max(64, selW - 16))
                let e = encode(img, img.width, img.height, gid: "cv_sb_")
                selBigGroup = { x, y in self.group("selection_big", e, box, box, x, y) }
            }
            if smallKind == nil, let u = Converter.find(tu, (sel["Small"] as? String) ?? "selection_small.png"), let raw = ImageKit.load(u) {
                let img = applyTint(raw)
                sw = img.width
                let e = encode(img, img.width, img.height, gid: "cv_ss_")
                selSmallGroup = { x, y in self.group("selection_small", e, Double(img.width), Double(img.height), x, y) }
            }
        }
        // Clover SVG tile = selection + 16 (+8 space); classic = selection (+8) -> box = width - 16
        let selBox = bigKind != nil ? 128 : max(64, selW - 16)

        // Icons: either built-in style fragments or the theme's own images
        /// Built-in icon: the wallpaper version when chosen and available, else the style's own one.
        func styleFrag(_ s: String, _ id: String) -> String? {
            if options.wallpaper {
                let base = s == "disk-grey" ? "disk" : s
                if let t = Assets.text("Styles/\(base)-wallpaper/\(id).svgfrag") { return t }
            }
            return Assets.text("Styles/\(s)/\(id).svgfrag")
        }
        func present(_ id: String) -> Bool {
            if let s = style { return Assets.url("Styles/\(s)/\(id).svgfrag") != nil }
            guard let d = iconsDir else { return false }
            return Converter.iconFile(d, id) != nil
        }
        /// Loads a theme icon. PNG: own size. ICNS: largest image inside, shown at `nominal` wide.
        func loadIcon(_ id: String, nominal: Int) -> (RGBA, Int, Int)? {
            guard let d = iconsDir, let u = Converter.iconFile(d, id), let raw = ImageKit.load(u) else { return nil }
            let img = applyTint(raw)
            if u.pathExtension.lowercased() == "icns" {
                let h = max(1, Int((Double(nominal) * Double(img.height) / Double(img.width)).rounded()))
                return (img, nominal, h)
            }
            return (img, img.width, img.height)
        }
        /// Icon group at (x, y); `cell` centres smaller icons in a cell of that size.
        let isSmall = { (id: String) -> Bool in Converter.smallIDs.contains(id) }
        let shrinkOS = bigKind == "indicator" ? Converter.indicatorShrink : 1
        func iconGroup(_ id: String, _ x: Double, _ y: Double, cell: Double? = nil) -> String? {
            let shrink = isSmall(id) ? 1 : shrinkOS
            if let s = style {
                guard let f = styleFrag(s, id) else { return nil }
                let size: Double = isSmall(id) ? 64 : 128
                let off = cell.map { ($0 - size) / 2 } ?? 0
                return fragGroup(id, f, x + off, y + off, shrink: shrink, box: size)
            }
            let nominal = Converter.smallIDs.contains(id) ? 48 : 128
            guard let loaded = loadIcon(id, nominal: nominal) else { return nil }
            let (img, w, h) = loaded
            let gid = "cv_" + id.replacingOccurrences(of: "_", with: "") + "_"
            let ox = cell.map { ($0 - Double(w)) / 2 } ?? 0
            let oy = cell.map { ($0 - Double(h)) / 2 } ?? 0
            return group(id, encode(img, w, h, gid: gid), Double(w), Double(h), x + ox, y + oy, shrink: shrink)
        }

        var osPresent: [String] = []
        for id in Converter.osIDs where present(id) { osPresent.append(id) }
        if style == nil {
            for id in Converter.osIDs.map({ $0 + "_night" }) where present(id) { osPresent.append(id) }
        }
        let smalls = Converter.smallIDs.filter { present($0) }
        let row = Array(Converter.previewOS.filter { osPresent.contains($0) }.prefix(7))
        let pitch = Double(selBox + 24)
        let x0 = Double(VW) / 2 - (Double(row.count) * pitch - 24) / 2
        let rowY = 409.0
        if let sb = selBigGroup, !row.isEmpty {
            vis += sb(x0 + pitch * Double(min(3, row.count - 1)), rowY)
        }
        for (i, id) in row.enumerated() {
            if let g = iconGroup(id, x0 + pitch * Double(i), rowY, cell: Double(selBox)) { vis += g }
        }
        let tools = Array(smalls.prefix(6))
        let t0 = Double(VW) / 2 - (Double(tools.count) * Double(sw + 8) - 8) / 2
        let toolY = 562.0
        if let ss = selSmallGroup, !tools.isEmpty { vis += ss(t0, toolY) }
        for (i, id) in tools.enumerated() {
            if let g = iconGroup(id, t0 + Double(sw + 8) * Double(i), toolY, cell: Double(sw)) { vis += g }
        }
        var n = 0
        for id in osPresent.filter({ !row.contains($0) }) + smalls.filter({ !tools.contains($0) }) {
            if let g = iconGroup(id, Double(20 + (n % 13) * 138), Double(20 + (n / 13) * 138)) {
                hid += g
                n += 1
            }
        }

        // Badges / volume icons
        let bd = th["Badges"] as? [String: Any] ?? [:]
        var show = Converter.bool(bd["Show"])
        var swap = Converter.bool(bd["Swap"])
        let scale = Converter.int(bd["Scale"]) ?? 4
        let offX = Converter.int(bd["OffsetX"])
        let offY = Converter.int(bd["OffsetY"])
        if style != nil { show = true; swap = true }      // style volume icons are pre-scaled badges
        // With swap, the drive icon is the badge: pre-scale it and draw it at 100 % in a 128 canvas
        // lying exactly on the OS icon (Clover's own downscale samples 1 pixel in 4).
        let prescale = show && swap
        var vn = 0
        for id in Converter.volIDs {
            let x = Double(20 + (vn % 13) * 138)
            if let s = style {
                guard let f = styleFrag(s, id) else { continue }
                hid += fragGroup(id, f, x, 700, shrink: shrinkOS)
                vn += 1
                continue
            }
            guard let loaded = loadIcon(id, nominal: 128) else { continue }
            var img = loaded.0
            var nw = loaded.1, nh = loaded.2
            let iw = 128
            if prescale {
                let s = Double(scale) / 16
                let bw = max(1, Int((Double(nw) * s).rounded()))
                let bh = max(1, Int((Double(nh) * s).rounded()))
                if let small = ImageKit.resize(img, bw, bh) {
                    var rx = offX ?? ((selW - 8 - bw) - (selW - iw) / 2)
                    var ry = offY ?? ((selW - 8 - bh) - (selW - iw) / 2)
                    rx = max(0, min(rx, iw - bw)); ry = max(0, min(ry, iw - bh))
                    let canvas = RGBA(width: iw, height: iw)
                    for yy in 0..<min(bh, iw - ry) {
                        for xx in 0..<min(bw, iw - rx) {
                            let s0 = small.index(xx, yy), d0 = canvas.index(xx + rx, yy + ry)
                            for c in 0..<4 { canvas.px[d0 + c] = small.px[s0 + c] }
                        }
                    }
                    img = canvas
                    nw = iw; nh = iw
                }
            }
            let gid = "cv_" + id.replacingOccurrences(of: "_", with: "") + "_"
            hid += group(id, encode(img, nw, nh, gid: gid), Double(nw), Double(nh), x, 700, shrink: shrinkOS)
            vn += 1
        }

        // Pointer
        if let d = iconsDir, style == nil, let u = Converter.iconFile(d, "pointer"), let raw = ImageKit.load(u) {
            let img = applyTint(raw)
            hid += group("pointer", encode(img, img.width, img.height, gid: "cv_ptr_"), Double(img.width), Double(img.height), 20, 20)
        } else if let f = Assets.text("Pointer/pointer.svgfrag") {
            hid += fragGroup("pointer", f, 20, 20)
        }

        // Assemble
        guard let tURL = Converter.templateURL(), var t = try? String(contentsOf: tURL, encoding: .utf8) else {
            throw ConvertError.noTemplate
        }
        let badges = show ? (swap ? "swap show" : "show") : ""
        t = t.replacingOccurrences(of: "{{BADGES}}", with: badges)
        if prescale {
            t = t.replacingOccurrences(of: "{{BOX}}", with: "0").replacingOccurrences(of: "{{BOY}}", with: "0")
                .replacingOccurrences(of: "{{BSCALE}}", with: "16")
        } else {
            t = t.replacingOccurrences(of: "{{BOX}}", with: String(offX ?? 65535))
                .replacingOccurrences(of: "{{BOY}}", with: String(offY ?? 65535))
                .replacingOccurrences(of: "{{BSCALE}}", with: String(scale))
        }
        let selColour = (sel["Color"] as? String) ?? "0xFFFFFF7F"
        t = t.replacingOccurrences(of: "{{SELCOLOR}}", with: Converter.xmlEscape(selColour))
        t = t.replacingOccurrences(of: "{{AUTHOR}}", with: Converter.xmlEscape((root["Author"] as? String) ?? ""))
        t = t.replacingOccurrences(of: "{{YEAR}}", with: Converter.xmlEscape((root["Year"] as? String) ?? ""))
        t = t.replacingOccurrences(of: "{{DESC}}", with: Converter.xmlEscape("\(name) - vector theme"))
        // Text: embedded SVG font + one colour for every text
        var fam = options.fontFamily
        var fontText = Assets.text("Fonts/\(fam).svgfont")
        if fontText == nil {
            fam = "RobotoCondensed-Regular"
            fontText = Assets.text("Fonts/\(fam).svgfont")
        }
        guard let fontBody = fontText else { throw ConvertError.missingResource("Fonts/\(fam).svgfont") }
        t = t.replacingOccurrences(of: "{{FONT}}", with: fontBody)
            .replacingOccurrences(of: "{{FONTFAMILY}}", with: fam)
            .replacingOccurrences(of: "{{TEXTCOL}}", with: options.textHex)
            .replacingOccurrences(of: "{{TEXTOP}}", with: String(format: "%.2f", max(0, min(1, options.textOpacity))))
        log.append("Text: \(fam), \(options.textHex) at \(Int((options.textOpacity * 100).rounded())) %")
        let content = "<g id=\"CVPreview\">\(vis)</g>\n<g id=\"CVHidden\" style=\"display:none\">\(hid)</g>\n"
        t = t.replacingOccurrences(of: "<!--CV_CONTENT-->", with: content)

        let outDir = outputParent.appendingPathComponent("\(name)-Vector")
        do {
            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            let svgURL = outDir.appendingPathComponent("theme.svg")
            try t.write(to: svgURL, atomically: true, encoding: .utf8)
            outputFile = svgURL
            if let tu = themeURL, let shot = Converter.find(tu, "screenshot.png") {
                let dst = outDir.appendingPathComponent("screenshot.png")
                try? FileManager.default.removeItem(at: dst)
                try? FileManager.default.copyItem(at: shot, to: dst)
            }
        } catch {
            throw ConvertError.write(error.localizedDescription)
        }
        let iconsFrom = style.map { "style \($0)\(options.wallpaper ? " + wallpaper" : "")" } ?? "theme"
        log.append("Icons (\(iconsFrom)): \(osPresent.count) OS, \(smalls.count) tools; badges \"\(badges)\"\(prescale ? " (pre-scaled)" : "")")
        log.append("Written: \(outDir.path)/theme.svg (\(t.utf8.count / 1024) KB)")
        return log
    }

    static func templateURL() -> URL? {
        if let u = Bundle.main.url(forResource: "template", withExtension: "svg") { return u }
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        for c in [exe.appendingPathComponent("../Resources/template.svg"),
                  exe.appendingPathComponent("template.svg"),
                  URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/template.svg")]
        where FileManager.default.fileExists(atPath: c.path) {
            return c
        }
        return nil
    }
}
