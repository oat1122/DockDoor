import AppKit
import Testing
@testable import WindowTaskbar

@MainActor
struct FolderAppearanceTests {
    private let defaults: UserDefaults
    private let suite = "FolderAppearanceTests-\(UUID().uuidString)"
    private let path = "/Volumes/SSD-1/work"

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    private func cleanUp() { defaults.removePersistentDomain(forName: suite) }

    /// Red, green, blue, alpha at a point given from the top left, 0...1.
    private func pixel(_ image: NSImage, x: CGFloat, y: CGFloat) throws -> [CGFloat] {
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init))
        let color = try #require(bitmap.colorAt(x: Int(CGFloat(bitmap.pixelsWide) * x), y: Int(CGFloat(bitmap.pixelsHigh) * y))?
            .usingColorSpace(.sRGB))
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
    }

    private func writePicture(width: Int, height: Int, fill: CGRect...) throws -> URL {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(fill)
        let png = try #require(context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) })
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try png.write(to: url)
        return url
    }

    @Test func lookSurvivesARelaunch() {
        defer { cleanUp() }
        let store = PinnedFolderStore(defaults: defaults)
        store.add(path)
        store.setAppearance(FolderAppearance(color: .green, symbol: .code), for: path + "/")
        let reloaded = PinnedFolderStore(defaults: defaults)
        #expect(reloaded.appearance(for: path) == FolderAppearance(color: .green, symbol: .code))
        #expect(reloaded.appearance(for: "/other").isDefault)
    }

    @Test func newLookShowsTheIconInsteadOfTheStack() {
        defer { cleanUp() }
        let store = PinnedFolderStore(defaults: defaults)
        store.add(path)
        #expect(store.displayMode(for: path) == .stack)
        store.setAppearance(FolderAppearance(color: .red), for: path)
        #expect(store.displayMode(for: path) == .folder)
        store.setDisplayMode(.stack, for: path)
        store.setAppearance(FolderAppearance(color: .red), for: path)
        #expect(store.displayMode(for: path) == .folder)
    }

    @Test func resetAndUnpinForgetTheLook() {
        defer { cleanUp() }
        let store = PinnedFolderStore(defaults: defaults)
        store.add(path)
        store.setAppearance(FolderAppearance(symbol: .star), for: path)
        store.setAppearance(FolderAppearance(), for: path)
        #expect(PinnedFolderStore(defaults: defaults).appearances.isEmpty)
        store.setAppearance(FolderAppearance(symbol: .star), for: path)
        store.remove(path)
        #expect(PinnedFolderStore(defaults: defaults).appearances.isEmpty)
    }

    @Test func unknownStoredValuesAreIgnored() {
        #expect(FolderAppearance(stored: ["color": "plaid", "symbol": "no.such.symbol", "image": "text"]).isDefault)
    }

    @Test func colorOrSymbolReplacesAPicture() {
        let picture = FolderAppearance(image: Data([1]))
        #expect(picture.with(color: .red) == FolderAppearance(color: .red))
        #expect(picture.with(symbol: .star) == FolderAppearance(symbol: .star))
        #expect(FolderAppearance(color: .red).with(symbol: .star) == FolderAppearance(color: .red, symbol: .star))
    }

    @Test(arguments: FolderSymbol.allCases)
    func symbolExists(symbol: FolderSymbol) {
        #expect(NSImage(systemSymbolName: symbol.rawValue, accessibilityDescription: nil) != nil)
    }

    @Test(arguments: FolderColor.allCases)
    func folderTakesTheColor(color: FolderColor) throws {
        let image = FolderArtwork.image(for: FolderAppearance(color: color), folderIcon: NSWorkspace.shared.icon(for: .folder), dark: true)
        let front = try pixel(image, x: 0.5, y: 0.6)
        for (drawn, wanted) in zip(front, [color.rgb.red, color.rgb.green, color.rgb.blue]) {
            #expect(abs(drawn - wanted) < 0.15)
        }
        #expect(try pixel(image, x: 0.01, y: 0.01)[3] < 0.05)
    }

    @Test func pictureIsTrimmedCenteredAndRounded() throws {
        let url = try writePicture(width: 400, height: 400, fill: CGRect(x: 10, y: 10, width: 100, height: 100))
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try #require(FolderArtwork.pictureData(from: url))
        let image = FolderArtwork.image(for: FolderAppearance(image: data), folderIcon: NSImage(), dark: false)
        #expect(try pixel(image, x: 0.5, y: 0.5)[3] > 0.95)
        #expect(try pixel(image, x: 0.5, y: 0.13)[3] > 0.95)
        #expect(try pixel(image, x: 0.11, y: 0.11)[3] < 0.2)
        #expect(try pixel(image, x: 0.04, y: 0.5)[3] < 0.05)
    }

    @Test func logoTouchingItsCornersIsNotRounded() throws {
        let url = try writePicture(width: 400, height: 400, fill: CGRect(x: 0, y: 0, width: 100, height: 400),
                                   CGRect(x: 300, y: 0, width: 100, height: 400), CGRect(x: 0, y: 150, width: 400, height: 100))
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try #require(FolderArtwork.pictureData(from: url))
        let image = FolderArtwork.image(for: FolderAppearance(image: data), folderIcon: NSImage(), dark: false)
        #expect(try pixel(image, x: 0.11, y: 0.11)[3] > 0.95)
        #expect(try pixel(image, x: 0.5, y: 0.15)[3] < 0.05)
    }

    @Test func blackIconStillTakesTheColor() throws {
        let black = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor.black.setFill()
            rect.fill()
            NSColor(white: 0.2, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 64, height: 16).fill()
            return true
        }
        let image = FolderArtwork.image(for: FolderAppearance(color: .red), folderIcon: black, dark: false)
        for y in [0.3, 0.9] {
            let drawn = try pixel(image, x: 0.5, y: y)
            #expect(drawn[0] > 0.9)
            #expect(drawn[1] < 0.65)
        }
    }

    @Test func unusablePicturesAreRefused() throws {
        let empty = try writePicture(width: 50, height: 50, fill: .zero)
        let text = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try Data("not a picture".utf8).write(to: text)
        defer { [empty, text].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(FolderArtwork.pictureData(from: empty) == nil)
        #expect(FolderArtwork.pictureData(from: text) == nil)
    }

    @Test func coverStoreKeepsOneImageUntilTheLookChanges() {
        defer { cleanUp() }
        let store = PinnedFolderStore(defaults: defaults)
        let covers = PinnedFolderCoverStore(appearanceProvider: { store.appearance(for: $0) })
        let plain = covers.folderIcon(forPath: path, dark: true)
        #expect(covers.folderIcon(forPath: path, dark: true) === plain)
        store.setAppearance(FolderAppearance(color: .pink), for: path)
        let pink = covers.folderIcon(forPath: path, dark: true)
        #expect(pink !== plain)
        #expect(covers.folderIcon(forPath: path, dark: true) === pink)
    }
}
