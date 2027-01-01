import SwiftUI

struct JournalSuggestionsBar: View {
    let matches: [String]
    let choose: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 16) {
                ForEach(matches, id: \.self) { name in
                    Button { choose(name) } label: {
                        Text(verbatim: name).lineLimit(1).frame(minHeight: 44)
                    }
                    .accessibilityHint("Fill item name")
                    .accessibilityIdentifier("complete-\(name)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: 44)
    }
}
