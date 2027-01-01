import SwiftUI

struct JournalSuggestionsBar: View {
    let matches: [String]
    var hint = "Fill item name"
    let choose: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 16) {
                ForEach(matches, id: \.self) { name in
                    Button { choose(name) } label: {
                        Text(verbatim: name).lineLimit(1).frame(minHeight: 44)
                    }
                    .accessibilityHint(hint)
                    .accessibilityIdentifier("complete-\(name)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: 44)
    }
}
