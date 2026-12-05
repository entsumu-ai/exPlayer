import Foundation
import SwiftUI

struct TrackItem: Identifiable, Hashable {
    var id: String { relativePath }
    let name: String
    let fileName: String
    let relativePath: String
    let url: URL
    let fileSize: Int64

    var formattedSize: String {
        if fileSize <= 0 { return "" }
        let mb = Double(fileSize) / (1024.0 * 1024.0)
        if mb < 1.0 {
            return String(format: "%.0f KB", Double(fileSize) / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }
}

struct FolderItem: Identifiable, Hashable {
    var id: String { relativePath }
    let name: String
    let relativePath: String
    let url: URL
    let trackCount: Int
}

struct Playlist: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var trackPaths: [String] = []
}

enum LoopMode: String, Codable {
    case off
    case all
    case one
}

enum AppTheme: String, CaseIterable, Identifiable {
    case darkMono = "dark-mono"
    case lightMono = "light-mono"
    case cyber = "cyber"
    case sakura = "sakura"
    case midnight = "midnight"
    case retro = "retro"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .darkMono: return "ダーク"
        case .lightMono: return "ライト"
        case .cyber: return "サイバー"
        case .sakura: return "サクラ"
        case .midnight: return "ミッドナイト"
        case .retro: return "レトロ"
        }
    }

    var colorScheme: ColorScheme {
        self == .lightMono ? .light : .dark
    }

    var bgApp: Color {
        switch self {
        case .darkMono: return Color(hex: 0x0E0E0E)
        case .lightMono: return Color(hex: 0xF4F4F7)
        case .cyber: return Color(hex: 0x0D1117)
        case .sakura: return Color(hex: 0x1C1214)
        case .midnight: return Color(hex: 0x060A12)
        case .retro: return Color(hex: 0x141914)
        }
    }

    var bgSurface: Color {
        switch self {
        case .darkMono: return Color(hex: 0x161616)
        case .lightMono: return Color(hex: 0xFFFFFF)
        case .cyber: return Color(hex: 0x161B22)
        case .sakura: return Color(hex: 0x281A1C)
        case .midnight: return Color(hex: 0x0E1624)
        case .retro: return Color(hex: 0x1C241C)
        }
    }

    var bgElevated: Color {
        switch self {
        case .darkMono: return Color(hex: 0x222222)
        case .lightMono: return Color(hex: 0xE9E9EE)
        case .cyber: return Color(hex: 0x21262D)
        case .sakura: return Color(hex: 0x362326)
        case .midnight: return Color(hex: 0x172338)
        case .retro: return Color(hex: 0x273327)
        }
    }

    var textPrimary: Color {
        switch self {
        case .darkMono: return Color(hex: 0xEAEAEA)
        case .lightMono: return Color(hex: 0x111111)
        case .cyber: return Color(hex: 0xE6EDF3)
        case .sakura: return Color(hex: 0xFCE4E6)
        case .midnight: return Color(hex: 0xE2E8F0)
        case .retro: return Color(hex: 0xD8F8D8)
        }
    }

    var textSecondary: Color {
        switch self {
        case .darkMono: return Color(hex: 0x8E8E93)
        case .lightMono: return Color(hex: 0x666666)
        case .cyber: return Color(hex: 0x8B949E)
        case .sakura: return Color(hex: 0xDCA7AB)
        case .midnight: return Color(hex: 0x94A3B8)
        case .retro: return Color(hex: 0x86B486)
        }
    }

    var accent: Color {
        switch self {
        case .darkMono: return Color(hex: 0xFFFFFF)
        case .lightMono: return Color(hex: 0x111111)
        case .cyber: return Color(hex: 0x00F3FF)
        case .sakura: return Color(hex: 0xFFB7C5)
        case .midnight: return Color(hex: 0xFFD700)
        case .retro: return Color(hex: 0x7CFF7C)
        }
    }

    var accentText: Color {
        switch self {
        case .lightMono: return Color(hex: 0xFFFFFF)
        default: return Color(hex: 0x0E0E0E)
        }
    }

    var folderColor: Color {
        switch self {
        case .darkMono: return Color(hex: 0xA0A0A5)
        case .lightMono: return Color(hex: 0x6B7280)
        case .cyber: return Color(hex: 0xFFCA28)
        case .sakura: return Color(hex: 0xFFB7C5)
        case .midnight: return Color(hex: 0xFFD700)
        case .retro: return Color(hex: 0xA3E635)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
