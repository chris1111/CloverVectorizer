import SwiftUI
import AppKit
import UniformTypeIdentifiers

let appVersion = "2.11"
let appCopyright = "Copyright © 2026 chris1111, All Right Reserved."

/// Localized text (Resources/<language>.lproj/Localizable.strings; the app follows the macOS language).
func L(_ key: String) -> String {
    return NSLocalizedString(key, comment: "")
}

/// Localized format string filled with arguments.
func LF(_ key: String, _ args: CVarArg...) -> String {
    return String(format: NSLocalizedString(key, comment: ""), arguments: args)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing the window quits the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

@main
struct CloverVectorizerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Clover Vectorizer \(appVersion)") {
            ContentView()
                .frame(minWidth: 780, minHeight: 660)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(L("About Clover Vectorizer")) { showAbout() }
            }
        }
    }

    private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Clover Vectorizer",
            .applicationVersion: appVersion,
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): appCopyright
        ])
    }
}

// MARK: - Previews (PNG images rendered from the vector resources)

enum PreviewCache {
    private static var cache: [String: NSImage] = [:]
    static func image(_ rel: String) -> NSImage? {
        if let i = cache[rel] { return i }
        guard let u = Assets.url(rel), let i = NSImage(contentsOf: u) else { return nil }
        cache[rel] = i
        return i
    }
}

/// A selectable choice: picture + title.
struct Tile: View {
    let image: NSImage?
    let symbol: String
    let title: String
    let selected: Bool
    var height: CGFloat = 64
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.78))
                    if let img = image {
                        Image(nsImage: img).resizable().scaledToFit().padding(6)
                    } else {
                        Image(systemName: symbol).font(.system(size: 26)).foregroundColor(.white.opacity(0.85))
                    }
                }
                .frame(height: height)
                Text(title).font(.caption).lineLimit(1)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 11).fill(selected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected ? Color.accentColor : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

enum Screen {
    case home
    case classic(ThemeInfo)
    case template
}

struct ContentView: View {
    @State private var screen: Screen = .home
    @State private var log = ""
    @State private var busy = false
    @State private var targeted = false
    @State private var bgTargeted = false

    @State private var iconChoice = "keep"        // "keep" or a style id
    @State private var wallpaper = true           // macOS icons show their wallpaper (default)
    @State private var fontChoice = "RobotoCondensed-Regular"
    @State private var textColour = Color.white
    @State private var bannerColour = Color(red: 0.949, green: 0.957, blue: 0.969)
    @State private var selBigChoice = "keep"      // icons selection: "keep" or a selection id
    @State private var selSmallChoice = "keep"    // tools selection: "keep" or a selection id
    @State private var accent = Color(red: 0.353, green: 0.784, blue: 0.980)
    @State private var bgChoice = "midnight"      // built-in background id or "image"
    @State private var bgImage: URL? = nil
    @State private var bgChecking = false          // a dropped background is being analysed
    @State private var bgNote = ""
    @State private var bgRefused = false
    @State private var themeName = "MyCloverTheme"
    @State private var tintOn = false
    @State private var tint = Color(red: 0.545, green: 0.361, blue: 0.965)
    @AppStorage("destinationPath") private var destPath = ""

    var body: some View {
        VStack(spacing: 12) {
            switch screen {
            case .home:
                home
            case .classic(let info):
                options(classic: info)
            case .template:
                options(classic: nil)
            }
            if !log.isEmpty {
                ScrollView {
                    Text(log)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                }
                .frame(height: 110)
                .background(Color(NSColor.textBackgroundColor))
                .cornerRadius(6)
            }
        }
        .padding(16)
    }

    // MARK: home: two cards

    private var home: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .foregroundColor(targeted ? .accentColor : .secondary)
                VStack(spacing: 10) {
                    Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 42))
                    Text(L("Drop a classic Clover theme")).font(.headline)
                    Text(L("theme.plist + PNG / ICNS icons")).font(.caption).foregroundColor(.secondary)
                    Button(L("Choose Theme…")) { chooseTheme() }.disabled(busy)
                }
            }
            .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
                loadDroppedURL(providers) { openClassic($0) }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.10))
                RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1)
                VStack(spacing: 10) {
                    Image(systemName: "square.grid.2x2").font(.system(size: 42))
                    Text(L("Choose template from the App")).font(.headline)
                    Text(L("built-in vector icons, selections and backgrounds")).font(.caption).foregroundColor(.secondary)
                    Button(L("Start")) { openTemplate() }.disabled(busy)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: options (classic theme or template)

    @ViewBuilder
    private func options(classic info: ThemeInfo?) -> some View {
        HStack {
            Button(L("‹ Back")) { screen = .home; log = "" }.disabled(busy)
            Spacer()
            Text(info != nil ? LF("Classic theme: %@", info!.name) : L("New theme from the template")).font(.headline)
            Spacer()
            Button(L("Build…")) { build(info) }
                .keyboardShortcut(.defaultAction)
                .disabled(busy || bgChecking || (info == nil && bgChoice == "image" && bgImage == nil))
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let info = info {
                    HStack(spacing: 12) {
                        themeIcon(info).frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(info.latestID.map { LF("Newest macOS icon in the theme: %@", $0) } ?? L("This theme has no macOS icon"))
                            Text(info.latestID == "os_tahoe" ? L("os_tahoe is present.") : L("os_tahoe is missing: a built-in style adds every macOS icon."))
                                .font(.caption).foregroundColor(.secondary)
                            Text(LF("%ld OS icons found", info.osCount)).font(.caption).foregroundColor(.secondary)
                        }
                    }
                } else {
                    HStack {
                        Text(L("Theme name:"))
                        TextField("MyCloverTheme", text: $themeName).frame(maxWidth: 260)
                    }
                }

                Text(L("Icons")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                    if let info = info {
                        Tile(image: info.latestURL.flatMap { NSImage(contentsOf: $0) }, symbol: "questionmark",
                             title: L("Keep theme icons"), selected: iconChoice == "keep") { iconChoice = "keep" }
                    }
                    ForEach(Assets.styles, id: \.0) { s in
                        Tile(image: PreviewCache.image("Previews/style-\(s.0)\(wallpaper ? "-wallpaper" : "").png"), symbol: "photo",
                             title: s.1, selected: iconChoice == s.0) { iconChoice = s.0 }
                    }
                }
                Toggle(L("Wallpaper: macOS icons show their wallpaper (no apple)"), isOn: $wallpaper)
                    .disabled(iconChoice == "keep")

                Text(L("Selection – icons")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    if info != nil {
                        Tile(image: nil, symbol: "square.dashed", title: L("Keep theme selection"), selected: selBigChoice == "keep",
                             height: 80) { selBigChoice = "keep" }
                    }
                    ForEach(Assets.selections, id: \.0) { s in
                        Tile(image: PreviewCache.image("Previews/selection-big-\(s.0).png"), symbol: "photo",
                             title: s.1, selected: selBigChoice == s.0, height: 80) { selBigChoice = s.0 }
                    }
                }

                Text(L("Selection – tools")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    if info != nil {
                        Tile(image: nil, symbol: "square.dashed", title: L("Keep theme selection"), selected: selSmallChoice == "keep",
                             height: 60) { selSmallChoice = "keep" }
                    }
                    ForEach(Assets.selections, id: \.0) { s in
                        Tile(image: PreviewCache.image("Previews/selection-small-\(s.0).png"), symbol: "photo",
                             title: s.1, selected: selSmallChoice == s.0, height: 60) { selSmallChoice = s.0 }
                    }
                }
                if selBigChoice == "accent" || selSmallChoice == "accent" {
                    HStack {
                        Text(L("Accent colour"))
                        ColorPicker("Accent colour", selection: $accent, supportsOpacity: false).labelsHidden()
                    }
                }

                Text(L("Text")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                    ForEach(Assets.fonts, id: \.0) { f in
                        Tile(image: PreviewCache.image("Previews/font-\(f.0).png"), symbol: "textformat",
                             title: f.1, selected: fontChoice == f.0, height: 40) { fontChoice = f.0 }
                    }
                }
                HStack {
                    Text(L("Text colour (all texts)"))
                    ColorPicker("Text colour", selection: $textColour, supportsOpacity: true).labelsHidden()
                }
                if info == nil {
                    Text(L("Banner text")).font(.headline)
                    HStack {
                        Text(L("Colour of “Clover” in the banner"))
                        ColorPicker("Banner text colour", selection: $bannerColour, supportsOpacity: true).labelsHidden()
                    }
                }

                if info == nil {
                    Text(L("Background")).font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(Assets.backgrounds, id: \.0) { b in
                            Tile(image: PreviewCache.image("Previews/background-\(b.0).png"), symbol: "photo",
                                 title: b.1, selected: bgChoice == b.0, height: 80) { bgChoice = b.0 }
                        }
                        Tile(image: bgImage.flatMap { NSImage(contentsOf: $0) }, symbol: bgChecking ? "hourglass" : "photo.on.rectangle",
                             title: bgChecking ? L("Analysing…") : (bgImage?.lastPathComponent ?? L("Drop or choose an image…")),
                             selected: bgChoice == "image", height: 80) { if !bgChecking { chooseBackgroundImage() } }
                            .onDrop(of: [UTType.fileURL], isTargeted: $bgTargeted) { providers in
                                loadDroppedURL(providers) { url in checkBackground(url) }
                            }
                    }
                    if !bgNote.isEmpty {
                        Text(bgNote).font(.caption).foregroundColor(bgRefused ? .red : .secondary)
                    }
                } else {
                    HStack {
                        Toggle(L("Tint the theme's greys / glow"), isOn: $tintOn)
                        ColorPicker("Tint colour", selection: $tint, supportsOpacity: false)
                            .labelsHidden().disabled(!tintOn)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .disabled(busy)
        .overlay(busy ? ProgressView() : nil)
    }

    @ViewBuilder
    private func themeIcon(_ info: ThemeInfo) -> some View {
        if let u = info.latestURL, let img = NSImage(contentsOf: u) {
            Image(nsImage: img).resizable().scaledToFit()
        } else {
            Image(systemName: "questionmark.square.dashed").font(.system(size: 40)).foregroundColor(.secondary)
        }
    }

    // MARK: actions

    private func loadDroppedURL(_ providers: [NSItemProvider], _ then: @escaping (URL) -> Void) -> Bool {
        guard !busy, let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url = url else { return }
            // Let the drag session finish before opening any panel
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { then(url) }
        }
        return true
    }

    private func openClassic(_ url: URL) {
        do {
            let info = try Converter.analyze(url)
            iconChoice = "keep"
            selBigChoice = "keep"
            selSmallChoice = "keep"
            log = ""
            screen = .classic(info)
        } catch {
            log = LF("Error: %@", error.localizedDescription)
        }
    }

    private func openTemplate() {
        iconChoice = "tahoe"
        selBigChoice = "glass"
        selSmallChoice = "glass"
        bgChoice = "midnight"
        log = ""
        screen = .template
    }

    /// Shows a panel as a sheet on the app window (non-blocking), or as a free panel if no window.
    private func present(_ panel: NSOpenPanel, _ done: @escaping (URL?) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        let handler: (NSApplication.ModalResponse) -> Void = { r in
            let url = (r == .OK) ? panel.url : nil
            DispatchQueue.main.async { done(url) }
        }
        if let win = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }) {
            panel.beginSheetModal(for: win, completionHandler: handler)
        } else {
            panel.begin(completionHandler: handler)
        }
    }

    private func chooseTheme() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = L("Choose the classic Clover theme folder (with theme.plist)")
        panel.prompt = L("Choose Theme")
        present(panel) { url in
            if let url = url { openClassic(url) }
        }
    }

    /// Encodes the image like the build does: accepted if the vector background stays under the limit.
    private func checkBackground(_ url: URL) {
        guard !bgChecking else { return }
        bgChecking = true
        bgNote = LF("Analysing %@…", url.lastPathComponent)
        bgRefused = false
        DispatchQueue.global(qos: .userInitiated).async {
            let size = Converter.backgroundSize(url)
            DispatchQueue.main.async {
                bgChecking = false
                let limit = Converter.backgroundLimit
                let mb = { (b: Int) in String(format: "%.1f MB", Double(b) / 1_048_576) }
                guard let size = size else {
                    bgNote = LF("Refused: %@ could not be read as an image.", url.lastPathComponent)
                    bgRefused = true
                    return
                }
                if size <= limit {
                    bgImage = url
                    bgChoice = "image"
                    bgNote = LF("%1$@: %2$@ as vectors, OK.", url.lastPathComponent, mb(size))
                } else {
                    bgNote = LF("Refused: %1$@ is too detailed (%2$@ as vectors, limit %3$@). Choose another image.", url.lastPathComponent, mb(size), mb(limit))
                    bgRefused = true
                }
            }
        }
    }

    private func chooseBackgroundImage() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .bmp]
        panel.message = L("Choose a background image (it is scaled to fill the screen)")
        panel.prompt = L("Use Image")
        present(panel) { url in
            if let url = url { checkBackground(url) }
        }
    }

    /// Asks where to build (every time; the panel opens on the last folder used).
    private func pickDestination(near source: URL?, _ done: @escaping (URL?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if !destPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: destPath)
        } else if let s = source {
            panel.directoryURL = s.deletingLastPathComponent()
        }
        panel.message = L("Choose the folder where the vector theme will be built")
        panel.prompt = L("Build Here")
        present(panel) { url in
            if let url = url { destPath = url.path }
            done(url)
        }
    }

    private func rgb(_ c: Color) -> (Double, Double, Double)? {
        guard let n = NSColor(c).usingColorSpace(.sRGB) else { return nil }
        return (Double(n.redComponent) * 255, Double(n.greenComponent) * 255, Double(n.blueComponent) * 255)
    }

    private func build(_ info: ThemeInfo?) {
        guard !busy else { return }
        var opt = BuildOptions()
        opt.iconStyle = iconChoice == "keep" ? nil : iconChoice
        opt.wallpaper = wallpaper
        opt.fontFamily = fontChoice
        if let n = NSColor(bannerColour).usingColorSpace(.sRGB) {
            opt.bannerHex = String(format: "#%02x%02x%02x", Int((n.redComponent * 255).rounded()),
                                   Int((n.greenComponent * 255).rounded()), Int((n.blueComponent * 255).rounded()))
            opt.bannerOpacity = Double(n.alphaComponent)
        }
        if let n = NSColor(textColour).usingColorSpace(.sRGB) {
            opt.textHex = String(format: "#%02x%02x%02x", Int((n.redComponent * 255).rounded()),
                                 Int((n.greenComponent * 255).rounded()), Int((n.blueComponent * 255).rounded()))
            opt.textOpacity = Double(n.alphaComponent)
        }
        opt.selectionBig = selBigChoice == "keep" ? nil : selBigChoice
        opt.selectionSmall = selSmallChoice == "keep" ? nil : selSmallChoice
        if let a = rgb(accent) {
            opt.accentHex = String(format: "#%02x%02x%02x", Int(a.0.rounded()), Int(a.1.rounded()), Int(a.2.rounded()))
        }
        if info == nil {
            if bgChoice == "image", let u = bgImage { opt.background = .image(u) } else { opt.background = .builtIn(bgChoice) }
            opt.themeName = themeName
        } else {
            opt.background = .theme
            opt.tint = tintOn ? rgb(tint) : nil
        }
        pickDestination(near: info?.url) { dest in
            guard let dest = dest else {
                log = L("Cancelled: no destination folder chosen. Nothing was built.")
                return
            }
            run(info?.url, dest, opt)
        }
    }

    private func run(_ source: URL?, _ dest: URL, _ opt: BuildOptions) {
        busy = true
        log = LF("Building…\nBuild in: %@", dest.path)
        DispatchQueue.global(qos: .userInitiated).async {
            let started = Date()
            var text: String
            do {
                let converter = Converter(themeURL: source, outputParent: dest, options: opt)
                let lines = try converter.run()
                text = lines.joined(separator: "\n")
                text += "\n" + LF("Done in %.1f s", Date().timeIntervalSince(started))
                if let out = converter.outputFile {
                    DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([out]) }
                }
            } catch {
                text = LF("Error: %@", error.localizedDescription)
            }
            DispatchQueue.main.async {
                log = text
                busy = false
            }
        }
    }
}
