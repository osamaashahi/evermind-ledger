import SwiftUI

/// Feedback is confined to the current journal and never replaces the input.
struct JournalFeedback: View {
    let receipt: JournalReceipt
    let viewDay: (() -> Void)?
    let undo: (LedgerSession.JournalChange) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: message)
                .font(.subheadline).multilineTextAlignment(.leading)
                .lineLimit(2).monospacedDigit()
                .accessibilityIdentifier("journalFeedback")
            Spacer(minLength: 0)
            if let viewDay {
                Button("View day", action: viewDay)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("viewReceiptDay")
            }
            if let action = receipt.undo {
                Button("Undo") { undo(action) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("undoLastChange")
                    .accessibilityHint("Delete the entries from this save")
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 14)
        .foregroundStyle(Color.journalOnAction)
        .buttonStyle(.plain)
        .background(Color.journalAction, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }

    private var message: String {
        switch receipt.event {
        case .saved(let saved, let pending):
            if pending.isEmpty, saved.count == 1, let item = saved.first {
                return "Saved \(item.item) · \(item.price)"
            }
            if saved.isEmpty, pending.count == 1, let part = pending.first {
                return "\(part.item) · Price pending"
            }
            var lines: [String] = []
            if !saved.isEmpty { lines.append("\(saved.count) saved") }
            if !pending.isEmpty { lines.append("\(pending.count) pending") }
            return lines.joined(separator: " · ")
        case .confirmed(let items):
            if items.count == 1, let item = items.first { return "\(item.item) · \(item.price) recorded" }
            return "\(items.count) expenses saved"
        case .updated(let item): return "Updated \(item.item) · \(item.price)"
        }
    }
}
