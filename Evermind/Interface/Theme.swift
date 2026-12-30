import SwiftUI

extension Color {
    static let conversation = Color(uiColor: .systemBackground)
    static let paper = Color(uiColor: .secondarySystemBackground)
    static let ink = Color(red: 0.078, green: 0.094, blue: 0.125)
    static let actionBlue = Color(red: 0.126, green: 0.318, blue: 0.81)
}

/// The same three strokes and dot as the home screen icon.
struct Wordmark: View {
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Capsule().frame(width: 22, height: 4)
                HStack(spacing: 4) {
                    Capsule().frame(width: 14, height: 4)
                    Circle().fill(Color(red: 0.37, green: 0.60, blue: 1)).frame(width: 4, height: 4)
                }
                Capsule().frame(width: 22, height: 4)
            }
            .accessibilityHidden(true)
            Text("Evermind").font(.title3.weight(.semibold))
        }
        .foregroundStyle(.white)
    }
}
