# Clover Vectorizer

A macOS app that makes **vector Clover themes** (`theme.svg`):

- **from a classic Clover theme** (`theme.plist` + PNG / ICNS images), converted to vectors, or
- **from the app's built-in template**: vector icon styles, selections, backgrounds, banner, fonts.

Project page 🔎: ➤ [CloverVectorizer](https://chris1111.github.io/CloverVectorizer/) 

The result is a single `theme.svg` that Clover renders sharp at any screen resolution, with no PNG inside.

Copyright © 2026 chris1111, All Right Reserved. Licensed under the GNU General Public License v3 (see `LICENSE`).

### Download

Every push to the repository builds the app on GitHub Actions and publishes it in **Releases**
(`CloverVectorizer-<version>.zip`). The app is ad-hoc signed, not notarized: on first launch right-click it and
choose **Open**, or run `xattr -dr com.apple.quarantine CloverVectorizer.app`.

## Build

Requirements: macOS 12 or later, Xcode or the Command Line Tools (Swift 5.7+).

Double-click **`build_app.tool`**. It compiles the Swift package (`swift build -c release`), assembles
`CloverVectorizer.app` next to the script (binary, `Resources`, `Info.plist`, icon), signs it ad hoc and shows it in the Finder.

The workflow `.github/workflows/release.yml` runs the same script on a macOS runner, zips the app and recreates the
release (and its tag) named after the version in `build_app.tool` (`CFBundleShortVersionString`).

## Start the App
<img width="1012" height="804" alt="Screenshot-1" src="https://github.com/user-attachments/assets/aa883c82-811b-4324-9e84-530c2d60470a" />

## Choose Template from the App
<img width="1920" height="1080" alt="Screenshot-2" src="https://github.com/user-attachments/assets/db76c0a0-eba7-42b5-b7a7-913633bdf227" />



## Use

The window has two cards:

1. **Drop a classic Clover theme** (or *Choose Theme…*). The app reads `theme.plist`, shows the newest macOS icon of
   the theme (and tells if `os_tahoe` is missing), then lets you keep the theme's icons and selections or replace them
   with built-in ones. Optional tint for the theme's greys / glow.
2. **Choose template from the App**: a new theme from built-in parts only, with a theme name and a background
   (built-in, or your own image).

Options in both cases:

- **Icons**: keep the theme's icons, or one of the styles Tahoe, Disk, Disk grey, Square, Round.
  **Wallpaper** (on by default): macOS icons show their own wallpaper instead of a gradient and an apple.
- **Selection – icons** and **Selection – tools**, chosen separately: Glass, Glow, Outline, Accent (frames, accent
  colour chosen in the app) or Indicator (round arrow under the icons, oval under the tools).
- **Text**: one of 8 fonts and one colour (with opacity) for every text.
- **Banner text** (template): colour of "Clover" in the built-in banner.

The interface follows the macOS language, in 27 languages (`Resources/<language>.lproj/Localizable.strings`); the log details and the theme itself stay in English.

**Build…** asks for the destination folder every time and writes `<Destination>/<ThemeName>-Vector/theme.svg`
(plus the classic theme's `screenshot.png` if there is one).

## How it works

### The SVG theme Clover expects

Clover parses `theme.svg` with its own copy of nanosvg (`rEFIt_UEFI/libeg`). The theme is the Clovy layout by Slice
(`Resources/template.svg`: settings, menus, fonts, controls) with the content inserted at `<!--CV_CONTENT-->`.
Each icon is a group whose `id` is the Clover icon name (`os_tahoe`, `func_shutdown`, `vol_internal`,
`selection_big`, …) and whose size comes from a hidden `BoundingRect_<id>` rectangle. The design canvas is
1821 x 1024: at a 1024 px high screen Clover draws at scale 1, so a 128 icon of a classic theme stays 128 px.

The visible part of the SVG is laid out like a boot screen (background, banner, a row of OS icons, the tools row),
so the file also previews well in a browser or a gallery; every other icon sits in a hidden group
(`display:none`), which Clover still parses.

Rules learned from Clover's parser and rasterizer, applied everywhere:

- the `BoundingRect` stays outside any scaled group, and a transparent rectangle covering the whole box keeps the
  content from being re-centred;
- no strokes (Clover scales stroke widths twice): every line is a filled outline;
- no single-arc circles (they fail): curves are polygons or several segments;
- a shape is drawn at about 98 % coverage at most, so semi-transparent layers are pre-compensated;
- a gradient is rendered through a 256-entry colour table, so a long gradient shows steps: wide gradients are cut
  into segments of at most 128 units;
- `clover:ditherCoarse="2"` on the background gradients removes banding rings.

### Converting images to vectors

Every bitmap (classic icons, banner, selections, backgrounds, user images, the macOS wallpapers of the built-in
icons) goes through the same encoder (`BandEncoder.swift`):

1. The image is resampled at a working resolution (up to 4 pixels per SVG unit) with Core Graphics.
2. It is cut into horizontal bands about one screen pixel high.
3. For each band the colour of every column is averaged (alpha-weighted, transparent columns take their neighbours'
   colour to avoid dark fringes).
4. That colour curve is simplified with Douglas–Peucker: only the stops needed to stay within a small colour error
   are kept, at pixel-precise positions (5 decimals).
5. The band becomes a rectangle filled with a horizontal `linearGradient` made of those stops, with `stop-opacity`
   for transparency. Bands overlap by one band, each layer with opacity a' = 1 − √(1 − a), so two layers give the
   original alpha despite Clover's coverage limit.

Uniform backgrounds become a single solid rectangle. A background image dropped in the app is analysed first: it is encoded the same way and refused (with a message) if it would exceed about 4 MB of SVG, as a very detailed image such as noise or grain would; ordinary wallpapers pass.

### Classic themes

- `theme.plist` gives the background (Tile, Scale, Crop), banner, selections, badges and author. Large backgrounds
  fill the screen; tiles start at the canvas origin.
- Icons are read as PNG or ICNS (largest image inside, shown at Clover's classic 128 size).
- The selection box is the classic selection width − 16, so the icon spacing is the same as in the classic theme.
- Badges: with *Show* + *Swap* the drive icon is pre-scaled with a good filter into a 128 canvas (BadgeScale 16),
  because Clover's own downscale samples one pixel in four.
- Optional tint: greys and glows are mapped to the chosen colour, coloured pixels are kept.

### Built-in parts (`Resources`)

They were generated once, outside the app, and checked by rendering them with Clover's own nanosvg compiled on a
host (same parser, same rasterizer as at boot). The app only assembles them:

- `Styles/<style>/<icon>.svgfrag`: 30 OS icons, 11 tools, 10 volume badges per style. Shapes are drawn as high
  resolution masks and traced into polygons; Linux logos are traced from original icons.
- `Styles/<style>-wallpaper/`: the 18 macOS versions (and Windows) with their wallpaper converted to gradient bands
  and clipped to the icon shape.
- `Selections/`, `Backgrounds/`, `Banner/`, `Pointer/`: selections (accent colour filled in by the app),
  vector gradient backgrounds, the Clover banner, the pointer.
- `Fonts/*.svgfont`: SVG fonts (glyph outlines) made from free fonts; the chosen one is embedded in `theme.svg`
  and the colour is written on the texts of `MessageRow` and the menus, which is where Clover reads its text faces.
- `Previews/*.png`: the pictures shown in the app, rendered from the same parts.

With the Indicator selection the OS icons are drawn at 86 % at the top of their box (badges follow), leaving room
for the round arrow drawn in `selection_big`.

## Credits

- Layout base: Clovy by Slice.
- Fonts: Roboto Condensed, Roboto, Inter, Open Sans, Montserrat, Fira Sans, DM Sans, Source Sans 3
  (SIL Open Font License / Apache License; texts in `Resources/Fonts/Licenses`).
