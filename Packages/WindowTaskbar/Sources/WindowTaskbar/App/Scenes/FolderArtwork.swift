import AppKit
import ImageIO
import UniformTypeIdentifiers

/// DockDoor: draws a pinned folder's icon in the user's color, with their symbol, or as their own picture.
@MainActor
enum FolderArtwork {
    /// Covers the largest icon a bar can draw on a 2x screen (89pt on a 120pt bar).
    nonisolated static let pixelSide = 192

    static func image(for appearance: FolderAppearance, folderIcon: NSImage, dark: Bool,
                      size: CGFloat = 64, pixelSide: Int = pixelSide) -> NSImage {
        if let data = appearance.image {
            guard let picture = NSImage(data: data) else { return folderIcon }
            picture.size = NSSize(width: size, height: size)
            return picture
        }
        // Some folders carry a mark of their own (Downloads, Music); a chosen symbol goes on a plain one.
        let base = appearance.symbol == nil ? folderIcon : NSWorkspace.shared.icon(for: .folder)
        guard let context = makeContext(side: pixelSide), let pixels = Pixels(context) else { return folderIcon }
        let full = NSRect(x: 0, y: 0, width: pixelSide, height: pixelSide)
        draw(in: context, dark: dark) { base.draw(in: full) }

        if let color = appearance.color { pixels.recolor(to: color.rgb) }
        if let symbol = appearance.symbol {
            let ink: NSColor = pixels.isLight ? NSColor(white: 0, alpha: 0.62) : NSColor(white: 1, alpha: 0.96)
            let configuration = NSImage.SymbolConfiguration(pointSize: CGFloat(pixelSide) / 2, weight: .semibold)
                .applying(.init(paletteColors: [ink]))
            if let glyph = NSImage(systemSymbolName: symbol.rawValue, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
            {
                draw(in: context, dark: dark) { glyph.draw(in: glyphRect(glyph.size, side: CGFloat(pixelSide))) }
            }
        }
        guard let result = context.makeImage() else { return folderIcon }
        return NSImage(cgImage: result, size: NSSize(width: size, height: size))
    }

    /// Centered on the front panel of the system folder, which sits below the middle of the icon.
    private static func glyphRect(_ glyph: NSSize, side: CGFloat) -> NSRect {
        let box = NSSize(width: side * 0.50, height: side * 0.42)
        let scale = min(box.width / glyph.width, box.height / glyph.height)
        let size = NSSize(width: glyph.width * scale, height: glyph.height * scale)
        return NSRect(x: (side - size.width) / 2, y: side * 0.425 - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: - The user's own picture

    /// Asks for a picture. Returns nil when the user cancels or the file is not a readable image.
    static func choosePicture() -> Data? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Choose a picture to use as the folder’s icon")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        if let data = pictureData(from: url) { return data }
        let alert = NSAlert()
        alert.messageText = String(localized: "This picture can’t be used")
        alert.informativeText = String(localized: "Choose another image file, such as a PNG or JPEG.")
        alert.runModal()
        return nil
    }

    /// The picture trimmed of empty margins and fitted to the size app icons have on the bar.
    static func pictureData(from url: URL) -> Data? {
        guard let source = loadPicture(url), let trimmed = trimmed(source), let context = makeContext(side: pixelSide) else { return nil }
        let side = CGFloat(pixelSide)
        let visible = side * ChipPillMetrics.bareIconVisibleSlot / ChipPillMetrics.bareIconSlot
        let scale = visible / CGFloat(max(trimmed.width, trimmed.height))
        let size = CGSize(width: CGFloat(trimmed.width) * scale, height: CGFloat(trimmed.height) * scale)
        let rect = CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height)
        context.interpolationQuality = .high
        if isFilledRectangle(trimmed) {
            let radius = min(size.width, size.height) * 0.215
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.clip()
        }
        context.draw(trimmed, in: rect)
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    private static let workingSide = 512

    private static func loadPicture(_ url: URL) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: workingSide,
        ]
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            // An .icns file holds every size of the icon.
            let largest = (0 ..< CGImageSourceGetCount(source)).max { pixelWidth(source, $0) < pixelWidth(source, $1) }
            if let largest, let image = CGImageSourceCreateThumbnailAtIndex(source, largest, options as CFDictionary) { return image }
        }
        // Vector files.
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0,
              let context = makeContext(side: workingSide) else { return nil }
        let side = CGFloat(workingSide), scale = side / max(image.size.width, image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        draw(in: context, dark: false) {
            image.draw(in: NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
        return context.makeImage()
    }

    private static func pixelWidth(_ source: CGImageSource, _ index: Int) -> Int {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    }

    /// nil when every pixel is transparent.
    private static func trimmed(_ image: CGImage) -> CGImage? {
        guard let context = makeContext(width: image.width, height: image.height) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let pixels = Pixels(context), let bounds = pixels.opaqueBounds else { return nil }
        return context.makeImage()?.cropping(to: bounds)
    }

    /// A photo rather than a logo or an icon, whose own outline must stay as it is.
    private static func isFilledRectangle(_ image: CGImage) -> Bool {
        guard let context = makeContext(width: image.width, height: image.height) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (Pixels(context)?.opaqueShare ?? 0) > 0.98
    }

    // MARK: - Bitmaps

    private static func makeContext(side: Int) -> CGContext? { makeContext(width: side, height: side) }

    private static func makeContext(width: Int, height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                         space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func draw(in context: CGContext, dark: Bool, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        guard let appearance = NSAppearance(named: dark ? .darkAqua : .aqua) else { return body() }
        appearance.performAsCurrentDrawingAppearance(body)
    }

    /// Premultiplied RGBA, top row first. Valid only while the context it came from is alive.
    private struct Pixels {
        private let context: CGContext
        private let bytes: UnsafeMutablePointer<UInt8>
        private let width: Int
        private let height: Int

        init?(_ context: CGContext) {
            guard let data = context.data else { return nil }
            self.context = context
            width = context.width
            height = context.height
            bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        }

        private func alpha(x: Int, y: Int) -> UInt8 { bytes[(y * width + x) * 4 + 3] }

        var opaqueShare: Double {
            let opaque = stride(from: 3, to: width * height * 4, by: 4).reduce(0) { $0 + (bytes[$1] > 250 ? 1 : 0) }
            return Double(opaque) / Double(width * height)
        }

        var opaqueBounds: CGRect? {
            var left = width, right = -1, top = height, bottom = -1
            for y in 0 ..< height {
                for x in 0 ..< width where alpha(x: x, y: y) > 8 {
                    left = min(left, x); right = max(right, x)
                    top = min(top, y); bottom = max(bottom, y)
                }
            }
            guard right >= left, bottom >= top else { return nil }
            return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        }

        /// 0...1, ignoring opacity.
        private func brightness(_ index: Int) -> Double {
            let alpha = Double(bytes[index + 3])
            guard alpha > 0 else { return 0 }
            return (0.2126 * Double(bytes[index]) + 0.7152 * Double(bytes[index + 1]) + 0.0722 * Double(bytes[index + 2])) / alpha
        }

        /// Brightness of the icon's main surface.
        private var typicalBrightness: Double {
            var histogram = [Int](repeating: 0, count: 256)
            var count = 0
            for index in stride(from: 0, to: width * height * 4, by: 4) where bytes[index + 3] > 230 {
                histogram[min(255, Int(brightness(index) * 255))] += 1
                count += 1
            }
            var seen = 0
            for (level, amount) in histogram.enumerated() {
                seen += amount
                if amount > 0, seen * 2 >= count { return Double(level) / 255 }
            }
            return 0
        }

        /// White ink would be hard to read here.
        var isLight: Bool { typicalBrightness > 0.75 }

        /// Keeps the icon's shading and swaps its hue: the main surface becomes `color`, darker parts darker, highlights lighter.
        func recolor(to color: (red: Double, green: Double, blue: Double)) {
            let reference = typicalBrightness
            // Next to a nearly black surface every ratio explodes, so compare by difference there.
            let isNearlyBlack = reference < 0.15
            for index in stride(from: 0, to: width * height * 4, by: 4) where bytes[index + 3] > 0 {
                let alpha = Double(bytes[index + 3])
                let shade = isNearlyBlack ? 1 + brightness(index) - reference : brightness(index) / reference
                func channel(_ value: Double) -> UInt8 {
                    let shaded = shade <= 1 ? value * shade : value + (1 - value) * min(1, (shade - 1) * 1.4)
                    return UInt8(max(0, min(alpha, (shaded * alpha).rounded())))
                }
                bytes[index] = channel(color.red)
                bytes[index + 1] = channel(color.green)
                bytes[index + 2] = channel(color.blue)
            }
        }
    }
}
