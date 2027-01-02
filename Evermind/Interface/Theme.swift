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

    // Soft palette, pre-mixed in sRGB from 54% category color and 46% journal gray.
    static func categoryInk(_ category: ExpenseCategory) -> Color {
        switch category {
        case .groceries: chartSage
        case .household: chartClay
        case .car: journalColor(paper: 0x806F60, ink: 0xA09283)
        case .utilities: journalColor(paper: 0x6C7D87, ink: 0x8FA1AC)
        case .dining: journalColor(paper: 0x917C52, ink: 0xB0A07B)
        case .transport: journalColor(paper: 0x847283, ink: 0xA097A9)
        case .health: journalColor(paper: 0x916D75, ink: 0xAD9298)
        case .shopping: journalColor(paper: 0x877368, ink: 0xA8988E)
        case .entertainment: journalColor(paper: 0x95765F, ink: 0xAE9681)
        case .education: journalColor(paper: 0x7F7F5B, ink: 0xA1A588)
        case .other: journalColor(paper: 0x7D776F, ink: 0x9F9F99)
        }
    }

    static let chartBackground = journalColor(paper: 0xE4D9C3, ink: 0x303936)
    static let chartOutline = journalColor(paper: 0xE4D9C3, ink: 0x526059)
    static let chartSilver = Color(uiColor: UIColor(journalRGB: 0xD2D9D5))
    static let chartText = journalColor(paper: 0x353433, ink: 0xE0DFD9)
    static let conversation = journalColor(paper: 0xEDE4D3, ink: 0x181E1B)
    static let paper = journalColor(paper: 0xF4ECDC, ink: 0x202823)
    static let journalPale = journalColor(paper: 0xE4D9C3, ink: 0x2A342E)
    static let daybookInk = journalColor(paper: 0x1F2A22, ink: 0xEDE4D3)
    static let journalBody = journalColor(paper: 0x343F37, ink: 0xC8C3B8)
    static let journalMuted = journalColor(paper: 0x6B6258, ink: 0x92968E)
    static let journalRule = journalColor(paper: 0xCFC2A6, ink: 0x324037)
    static let journalLeader = journalColor(paper: 0xC4B493, ink: 0x3E4D43)
    static let journalRuleSoft = Color.daybookInk.opacity(0.1)

    // AccentColor in the asset catalog uses the brighter #E06B55 for small links.
    static let journalAccent = journalColor(paper: 0xA83A2A, ink: 0xD65A43)
    static let chartSage = journalColor(paper: 0x687C6F, ink: 0x96AA99)
    static let chartClay = journalColor(paper: 0x956F62, ink: 0xAF9182)
    static let peakSealFill = journalColor(paper: 0xDCD9C7, ink: 0x2C3931)
    static let peakSealInk = journalColor(paper: 0x384D42, ink: 0xD2D9D5)
    static let journalPending = journalColor(paper: 0x73591F, ink: 0xC9A452)
    static let journalPendingFill = journalColor(paper: 0xEFE4CA, ink: 0x29251A)
    static let journalPendingBorder = journalColor(paper: 0x8A6D2A, ink: 0xC9A452).opacity(0.46)
    static let journalAction = Color.daybookInk
    static let journalOnAction = journalColor(paper: 0xF4ECDC, ink: 0x181E1B)
}

enum DaybookAppearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Warm paper"
    case dark = "Dark ink"

    static let defaultMode = DaybookAppearance.system
    var id: String { rawValue }
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return .unspecified
        }
    }
}

/// Set the override once on this scene's window. Changing a sheet's
/// preferredColorScheme back to nil can inherit the old presenting style.
struct DaybookWindowStyle: UIViewRepresentable {
    let appearance: DaybookAppearance

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {
        view.appearance = appearance
    }

    final class Anchor: UIView {
        var appearance = DaybookAppearance.system {
            didSet { apply() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window, window.overrideUserInterfaceStyle != appearance.interfaceStyle else { return }
            window.overrideUserInterfaceStyle = appearance.interfaceStyle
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

/// Compact selector shared by Daybook grouping and the Trends interval.
struct JournalSwitch<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let title: (Option) -> String
    let identifier: (Option) -> String
    let select: (Option) -> Void

    @Namespace private var indicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let active = option == selection
                Button {
                    guard !active else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.23)) {
                        select(option)
                    }
                } label: {
                    Text(verbatim: title(option))
                        .font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(active ? Color.daybookInk : Color.journalBody)
                        .padding(.horizontal, 11).padding(.vertical, 9).frame(minHeight: 44)
                        .background {
                            if active {
                                Capsule().fill(Color.paper)
                                    .overlay { Capsule().strokeBorder(Color.journalRule, lineWidth: 0.5) }
                                    .padding(.horizontal, 3).padding(.vertical, 8)
                                    .matchedGeometryEffect(id: "active", in: indicator)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier(identifier(option))
            }
        }
        .background { Capsule().fill(Color.journalPale).padding(.vertical, 5) }
        .accessibilityElement(children: .contain)
        .sensoryFeedback(.selection, trigger: selection)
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

/// The asset catalog switches between matching Paper and Ink renders.
/// Each includes the fade behind the total and the mist at the waterline.
struct JournalLandscape: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image("Rakaposhi")
            .resizable()
            .scaledToFit()
            .id(scheme)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct Wordmark: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(EvermindApp.displayName).foregroundStyle(Color.daybookInk)
            Text(".").foregroundStyle(Color.journalAccent).accessibilityHidden(true)
        }
        .font(.journalItalic(.largeTitle))
        .tracking(-1)
    }
}
