import Foundation

/// DockDoor: how a pinned folder's own icon is drawn. The default is the icon macOS gives the folder.
struct FolderAppearance: Equatable {
    var color: FolderColor?
    var symbol: FolderSymbol?
    /// PNG that replaces the folder icon. Color and symbol belong to the folder, so they don't combine with it.
    var image: Data?

    var isDefault: Bool { color == nil && symbol == nil && image == nil }

    func with(color: FolderColor?) -> FolderAppearance { FolderAppearance(color: color, symbol: symbol) }
    func with(symbol: FolderSymbol?) -> FolderAppearance { FolderAppearance(color: color, symbol: symbol) }

    init(color: FolderColor? = nil, symbol: FolderSymbol? = nil, image: Data? = nil) {
        self.color = color
        self.symbol = symbol
        self.image = image
    }

    init(stored: [String: Any]) {
        color = (stored["color"] as? String).flatMap(FolderColor.init)
        symbol = (stored["symbol"] as? String).flatMap(FolderSymbol.init)
        image = stored["image"] as? Data
    }

    var stored: [String: Any] {
        var result: [String: Any] = [:]
        result["color"] = color?.rawValue
        result["symbol"] = symbol?.rawValue
        result["image"] = image
        return result
    }
}

enum FolderColor: String, CaseIterable {
    case red, orange, yellow, green, teal, blue, indigo, purple, pink, brown, gray, graphite

    var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .red: (0.96, 0.36, 0.34)
        case .orange: (0.98, 0.60, 0.24)
        case .yellow: (0.98, 0.80, 0.28)
        case .green: (0.42, 0.78, 0.40)
        case .teal: (0.24, 0.74, 0.72)
        case .blue: (0.24, 0.52, 0.96)
        case .indigo: (0.42, 0.42, 0.90)
        case .purple: (0.70, 0.46, 0.92)
        case .pink: (0.98, 0.48, 0.70)
        case .brown: (0.68, 0.52, 0.38)
        case .gray: (0.62, 0.64, 0.67)
        case .graphite: (0.30, 0.32, 0.36)
        }
    }

    var menuTitle: String {
        switch self {
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .teal: String(localized: "Teal")
        case .blue: String(localized: "Blue")
        case .indigo: String(localized: "Indigo")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .brown: String(localized: "Brown")
        case .gray: String(localized: "Gray")
        case .graphite: String(localized: "Graphite")
        }
    }
}

/// Raw values are SF Symbol names available on macOS 13; they are what gets stored.
enum FolderSymbol: String, CaseIterable {
    case star = "star.fill"
    case heart = "heart.fill"
    case flag = "flag.fill"
    case home = "house.fill"
    case work = "briefcase.fill"
    case company = "building.2.fill"
    case people = "person.2.fill"
    case shop = "cart.fill"
    case money = "creditcard.fill"
    case chart = "chart.bar.fill"
    case search = "magnifyingglass"
    case web = "globe"
    case code = "chevron.left.forwardslash.chevron.right"
    case terminal = "terminal.fill"
    case server = "server.rack"
    case cloud = "cloud.fill"
    case tools = "hammer.fill"
    case settings = "gearshape.fill"
    case design = "paintbrush.fill"
    case photos = "photo.fill"
    case video = "film"
    case music = "music.note"
    case games = "gamecontroller.fill"
    case books = "book.fill"
    case school = "graduationcap.fill"
    case documents = "doc.text.fill"
    case downloads = "arrow.down.circle"
    case secure = "lock.fill"

    var menuTitle: String {
        switch self {
        case .star: String(localized: "Star")
        case .heart: String(localized: "Heart")
        case .flag: String(localized: "Flag")
        case .home: String(localized: "Home")
        case .work: String(localized: "Work")
        case .company: String(localized: "Company")
        case .people: String(localized: "People")
        case .shop: String(localized: "Shop")
        case .money: String(localized: "Money")
        case .chart: String(localized: "Chart")
        case .search: String(localized: "Search")
        case .web: String(localized: "Web")
        case .code: String(localized: "Code")
        case .terminal: String(localized: "Terminal")
        case .server: String(localized: "Server")
        case .cloud: String(localized: "Cloud")
        case .tools: String(localized: "Tools")
        case .settings: String(localized: "Settings")
        case .design: String(localized: "Design")
        case .photos: String(localized: "Photos")
        case .video: String(localized: "Video")
        case .music: String(localized: "Music")
        case .games: String(localized: "Games")
        case .books: String(localized: "Books")
        case .school: String(localized: "School")
        case .documents: String(localized: "Documents")
        case .downloads: String(localized: "Downloads")
        case .secure: String(localized: "Secure")
        }
    }
}
