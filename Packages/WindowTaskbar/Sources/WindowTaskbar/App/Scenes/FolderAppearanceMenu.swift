import AppKit

/// DockDoor: the folder chip's 「Folder Color」 and 「Folder Icon」 submenus.
@MainActor
enum FolderAppearanceMenu {
    static func items(for current: FolderAppearance, dark: Bool, onChange: @escaping (FolderAppearance) -> Void) -> [NSMenuItem] {
        var items = [
            submenu(String(localized: "Folder Color"), colorItems(current, dark: dark, onChange: onChange)),
            submenu(String(localized: "Folder Icon"), iconItems(current, onChange: onChange)),
        ]
        if !current.isDefault {
            items.append(ClosureMenuItem(String(localized: "Use Default Icon")) { onChange(FolderAppearance()) })
        }
        return items
    }

    private static func colorItems(_ current: FolderAppearance, dark: Bool, onChange: @escaping (FolderAppearance) -> Void) -> [NSMenuItem] {
        let folder = NSWorkspace.shared.icon(for: .folder)
        let colors: [FolderColor?] = [nil] + FolderColor.allCases
        return colors.map { color in
            let item = ClosureMenuItem(color?.menuTitle ?? String(localized: "Default")) { onChange(current.with(color: color)) }
            setImage(FolderArtwork.image(for: FolderAppearance(color: color), folderIcon: folder, dark: dark, size: 18, pixelSide: 36), of: item)
            item.state = current.image == nil && current.color == color ? .on : .off
            return item
        }
    }

    private static func iconItems(_ current: FolderAppearance, onChange: @escaping (FolderAppearance) -> Void) -> [NSMenuItem] {
        let none = ClosureMenuItem(String(localized: "None")) { onChange(current.with(symbol: nil)) }
        none.state = current.image == nil && current.symbol == nil ? .on : .off
        let symbols = FolderSymbol.allCases.map { symbol in
            let item = ClosureMenuItem(symbol.menuTitle) { onChange(current.with(symbol: symbol)) }
            setImage(NSImage(systemSymbolName: symbol.rawValue, accessibilityDescription: nil), of: item)
            item.state = current.symbol == symbol ? .on : .off
            return item
        }
        let picture = ClosureMenuItem(String(localized: "Choose Picture…")) {
            if let data = FolderArtwork.choosePicture() { onChange(FolderAppearance(image: data)) }
        }
        picture.state = current.image == nil ? .off : .on
        return [picture, .separator(), none] + symbols
    }

    /// See `StackPopupListMenu.setIcon`: macOS 27 may hide menu images that don't ask to be shown.
    private static func setImage(_ image: NSImage?, of item: NSMenuItem) {
        item.image = image
        if #available(macOS 27.0, *) { item.setValue(1, forKey: "preferredImageVisibility") }
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu()
        items.forEach(menu.addItem)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}
