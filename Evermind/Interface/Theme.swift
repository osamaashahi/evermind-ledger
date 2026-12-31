import SwiftUI
import UIKit

extension Color {
    static let conversation = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.071, green: 0.11, blue: 0.188, alpha: 1)
            : UIColor(red: 0.988, green: 0.984, blue: 0.965, alpha: 1)
    })
    static let paper = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.106, green: 0.161, blue: 0.255, alpha: 1)
            : .white
    })
    static let ink = Color(red: 0.071, green: 0.11, blue: 0.188)
    static let daybookInk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.975, green: 0.964, blue: 0.926, alpha: 1)
            : UIColor(red: 0.082, green: 0.137, blue: 0.204, alpha: 1)
    })
    static let actionBlue = Color(red: 0.137, green: 0.325, blue: 0.682)
    static let chatCanvas = Color.conversation
    static let chatSurface = Color.paper
}

enum DaybookAppearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Warm paper"
    case dark = "Dark ink"

    var id: String { rawValue }
    var scheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}

extension Font {
    static func journal(_ style: Font.TextStyle) -> Font {
        .system(style, design: .serif, weight: .semibold)
    }
}

struct Wordmark: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "book.fill").accessibilityHidden(true)
            Text("Evermind")
        }
        .font(.journal(.title2))
        .foregroundStyle(.white)
    }
}
