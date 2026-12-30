import SwiftUI

extension Color {
    static let chatCanvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.056, green: 0.062, blue: 0.081, alpha: 1)
            : UIColor(red: 0.959, green: 0.965, blue: 0.979, alpha: 1)
    })
    static let chatSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.122, green: 0.132, blue: 0.161, alpha: 1)
            : .white
    })
}

/// Short messages share a baseline with their time. A sentence can wrap
/// naturally without reserving a column for the stamp on every line.
struct SentMessage: View {
    let message: ChatMessage
    let posted: Bool

    private var time: String? {
        guard let milliseconds = message.receivedMS else { return nil }
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = message.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
        return date.formatted(style)
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 21,
                                           bottomTrailingRadius: 6, topTrailingRadius: 21, style: .continuous)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                copy
                stamp
            }
            .fixedSize()
            VStack(alignment: .trailing, spacing: 5) {
                copy
                stamp
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .background {
            shape.fill(LinearGradient(colors: [Color(red: 0.19, green: 0.385, blue: 0.875), .actionBlue],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    private var copy: some View {
        Text(verbatim: message.input.text)
            .font(.body)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityIdentifier("chatMessage-\(message.id)")
    }

    private var stamp: some View {
        HStack(spacing: 4) {
            if let time { Text(verbatim: time).monospacedDigit() }
            if message.state == .received {
                Image(systemName: "clock")
            } else {
                MessageTicks(double: posted)
            }
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(Color.white.opacity(0.92))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [time, status].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityIdentifier("messageStatus-\(message.id)")
    }

    private var status: String {
        if message.state == .received { return "Awaiting retry" }
        return posted ? "Expense saved" : "Saved to chat"
    }
}

/// The first mark means the message is on this device. A second mark
/// appears only when every line in this message has become a payment.
private struct MessageTicks: View {
    let double: Bool
    @ScaledMetric(relativeTo: .caption2) private var height: CGFloat = 10

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: height * 0.52))
            path.addLine(to: CGPoint(x: height * 0.33, y: height * 0.86))
            path.addLine(to: CGPoint(x: height * 1.05, y: height * 0.1))
            if double {
                path.move(to: CGPoint(x: height * 0.77, y: height * 0.71))
                path.addLine(to: CGPoint(x: height * 0.92, y: height * 0.86))
                path.addLine(to: CGPoint(x: height * 1.64, y: height * 0.1))
            }
        }
        .stroke(style: StrokeStyle(lineWidth: height * 0.15, lineCap: .round, lineJoin: .round))
        .frame(width: height * (double ? 1.64 : 1.05), height: height)
        .accessibilityHidden(true)
    }
}

extension View {
    func replyBubble() -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 6,
                                           bottomTrailingRadius: 21, topTrailingRadius: 21, style: .continuous)
        return self
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background {
                shape.fill(Color.chatSurface)
                    .shadow(color: .black.opacity(0.045), radius: 3, y: 1)
            }
    }
}
