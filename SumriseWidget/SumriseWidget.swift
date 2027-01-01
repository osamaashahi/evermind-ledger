import SwiftUI
import WidgetKit

private struct JournalDay: TimelineEntry {
    let date: Date
}

private struct Days: TimelineProvider {
    func placeholder(in context: Context) -> JournalDay { JournalDay(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (JournalDay) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<JournalDay>) -> Void) {
        let now = Date()
        let calendar = Calendar.autoupdatingCurrent
        let dates = (0...7).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
        completion(Timeline(entries: dates.map { JournalDay(date: $0) }, policy: .atEnd))
    }
}

/// No shared container. This extension has no access to the journal or its lock.
private struct ShortcutView: View {
    let day: JournalDay
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var scheme
    private var paper: Color {
        scheme == .dark ? Color(red: 0.094, green: 0.118, blue: 0.106) : Color(red: 0.929, green: 0.894, blue: 0.827)
    }
    private var ink: Color {
        scheme == .dark ? Color(red: 0.929, green: 0.894, blue: 0.827) : Color(red: 0.122, green: 0.165, blue: 0.133)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            (Text("Sumrise").italic() + Text(".").foregroundColor(Color.accentColor))
                .font(.system(.title2, design: .serif, weight: .medium))
            Text(day.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                .textCase(.uppercase)
                .font(.system(.caption2, design: .monospaced, weight: .medium))
                .tracking(0.6).padding(.top, 2)
            Spacer(minLength: 4)
            if family == .systemSmall {
                newExpense
            } else {
                HStack(spacing: 8) {
                    Link(destination: URL(string: "sumrise://new")!) { newExpense }
                    Link(destination: URL(string: "sumrise://today")!) {
                        Text("Today").frame(maxWidth: .infinity, minHeight: 36)
                            .background(paper, in: Capsule())
                            .overlay { Capsule().strokeBorder(ink.opacity(0.35)) }
                            .accessibilityLabel("Today’s spending")
                    }
                    Link(destination: URL(string: "sumrise://ask")!) {
                        Text("Ask").frame(maxWidth: .infinity, minHeight: 36)
                            .background(paper, in: Capsule())
                            .overlay { Capsule().strokeBorder(ink.opacity(0.35)) }
                            .accessibilityLabel("Ask about spending")
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(ink)
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // The medium widget has three explicit links. A tap outside them
        // opens the journal without requesting a new expense.
        .widgetURL(family == .systemSmall ? URL(string: "sumrise://new") : nil)
        .containerBackground(for: .widget) {
            ZStack {
                paper
                Image("Rakaposhi").resizable().scaledToFit()
                    .frame(maxWidth: .infinity)
                    .offset(y: family == .systemSmall ? 4 : 0)
                    .accessibilityHidden(true)
            }
        }
    }

    private var newExpense: some View {
        Label("Expense", systemImage: "plus")
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).frame(minHeight: 36)
            // System tint can flatten an opaque fill and its label into one
            // color. Outline the same capsule in accented or vibrant mode.
            .foregroundStyle(renderingMode == .fullColor ? paper : ink)
            .background {
                if renderingMode == .fullColor { Capsule().fill(ink) }
                else { Capsule().strokeBorder(ink) }
            }
            .widgetAccentable()
            .accessibilityLabel("New expense")
    }
}

@main
struct SumriseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SumriseJournal", provider: Days()) { day in
            ShortcutView(day: day)
        }
        .configurationDisplayName("Sumrise")
        .description("Add an expense, check today’s spending or ask a question.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
