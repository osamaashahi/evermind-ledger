import SwiftUI
import UIKit

private extension UIColor {
    convenience init(journalRGB value: UInt32) {
        self.init(red: CGFloat((value >> 16) & 0xff) / 255,
                  green: CGFloat((value >> 8) & 0xff) / 255,
                  blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }
}

extension Color {
    private static func journalColor(paper: UInt32, ink: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(journalRGB: traits.userInterfaceStyle == .dark ? ink : paper)
        })
    }

    static let conversation = journalColor(paper: 0xEDE4D3, ink: 0x181E1B)
    static let paper = journalColor(paper: 0xF4ECDC, ink: 0x202823)
    static let journalRaised = journalColor(paper: 0xF7F1E3, ink: 0x242E28)
    static let journalPale = journalColor(paper: 0xE4D9C3, ink: 0x2A342E)
    static let daybookInk = journalColor(paper: 0x1F2A22, ink: 0xEDE4D3)
    static let journalBody = journalColor(paper: 0x343F37, ink: 0xC8C3B8)
    static let journalMuted = journalColor(paper: 0x6B6258, ink: 0x92968E)
    static let journalRule = journalColor(paper: 0xCFC2A6, ink: 0x324037)
    static let journalLeader = journalColor(paper: 0xC4B493, ink: 0x3E4D43)
    static let journalRuleSoft = Color.daybookInk.opacity(0.1)

    // AccentColor in the asset catalog uses the brighter #E06B55 for small links.
    static let journalAccent = journalColor(paper: 0xA83A2A, ink: 0xD65A43)
    static let journalPending = journalColor(paper: 0x73591F, ink: 0xC9A452)
    static let journalPendingFill = journalColor(paper: 0xEFE4CA, ink: 0x29251A)
    static let journalPendingBorder = journalColor(paper: 0x8A6D2A, ink: 0xC9A452).opacity(0.46)
    static let journalAction = Color.daybookInk
    static let journalOnAction = journalColor(paper: 0xF4ECDC, ink: 0x181E1B)
    static let chatCanvas = Color.conversation
    static let chatSurface = Color.paper
}

enum DaybookAppearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Warm paper"
    case dark = "Dark ink"

    static let defaultMode = DaybookAppearance.dark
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
    // Point sizes at the default content size. Each face follows Dynamic Type.
    private static func journalSize(_ style: TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 38
        case .title: return 30
        case .title2: return 26
        case .title3: return 23
        case .headline: return 21
        case .body: return 20
        case .callout: return 19
        case .subheadline: return 18
        case .footnote: return 16
        case .caption: return 14
        case .caption2: return 13
        @unknown default: return 20
        }
    }

    static func journal(_ style: TextStyle) -> Font {
        .custom(style == .headline ? "EBGaramond-SemiBold" : "EBGaramond-Medium",
                size: journalSize(style), relativeTo: style)
    }

    static func journalItalic(_ style: TextStyle) -> Font {
        .custom("EBGaramond-MediumItalic", size: journalSize(style), relativeTo: style)
    }

    static func journalMeta(_ style: TextStyle) -> Font {
        let size: CGFloat
        switch style {
        case .caption2: size = 11
        case .caption: size = 12
        case .footnote: size = 13
        case .subheadline: size = 14
        default: size = 16
        }
        return .custom("EvermindMono-Medium", size: size, relativeTo: style)
    }
}

struct JournalLeader: View {
    var body: some View {
        GeometryReader { space in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0.5))
                path.addLine(to: CGPoint(x: space.size.width, y: 0.5))
            }
            .stroke(Color.journalLeader, style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.3, 2]))
        }
        .frame(height: 1)
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 5 }
        .layoutPriority(-1)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// A fixed aspect ratio keeps the sun and moon circular at every text size.
struct JournalLandscape: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Color.conversation
            .overlay {
                Image(scheme == .dark ? "Moonlight" : "Alpine")
                    .resizable()
                    .scaledToFit()
                    .hueRotation(.degrees(scheme == .dark ? 0 : -40))
                    .saturation(scheme == .dark ? 1 : 0.7)
                    .blendMode(scheme == .dark ? .lighten : .multiply)
            }
            .clipped()
            .compositingGroup()
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.15),
                .init(color: .black, location: 0.80),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom))
            .aspectRatio(1430.0 / 585.0, contentMode: .fit)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct Wordmark: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Evermind").foregroundStyle(Color.daybookInk)
            Text(".").foregroundStyle(Color.journalAccent).accessibilityHidden(true)
        }
        .font(.journalItalic(.largeTitle))
        .tracking(-1)
    }
}
