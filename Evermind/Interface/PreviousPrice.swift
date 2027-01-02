import SwiftUI

struct PreviousPrice: View {
    let value: String

    var body: some View {
        Text(verbatim: value)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .foregroundStyle(Color.journalBody)
            .accessibilityLabel(Text("Previous amount, \(value)"))
    }
}
