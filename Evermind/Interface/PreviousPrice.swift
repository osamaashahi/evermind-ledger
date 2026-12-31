import SwiftUI

/// Keep every digit readable. The stroke follows the rendered price,
/// including the currency code, grouping separators and Dynamic Type.
struct PreviousPrice: View {
    let value: String
    @ScaledMetric(relativeTo: .body) private var weight: CGFloat = 1.5

    var body: some View {
        Text(verbatim: value)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .foregroundStyle(Color.journalBody)
            .padding(.horizontal, 3)
            .overlay {
                PriceStrike()
                    .stroke(Color.journalAccent, style: StrokeStyle(lineWidth: weight, lineCap: .round))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .accessibilityLabel(Text("Previous amount, \(value)"))
    }
}

private struct PriceStrike: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.79))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.21))
        }
    }
}
