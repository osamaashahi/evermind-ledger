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

// Only the civil date and the original dial drawing are shared with the app.
extension Color {
    static var conversation: Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.094, green: 0.118, blue: 0.106, alpha: 1)
            : UIColor(red: 0.929, green: 0.894, blue: 0.827, alpha: 1) })
    }

    static var journalAccent: Color { .accentColor }
}

private struct ShortcutView: View {
    let day: JournalDay
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var scheme

    private var ink: Color {
        scheme == .dark ? Color(red: 0.929, green: 0.894, blue: 0.827) : Color(red: 0.122, green: 0.165, blue: 0.133)
    }

    private let addURL = URL(string: "sumrise://new")!

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Image(systemName: "plus").font(.title2.weight(.medium))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AccessoryWidgetBackground())
                    .accessibilityLabel("New expense")
            case .systemMedium: daybook
            default: quickEntry
            }
        }
        .foregroundStyle(renderingMode == .fullColor ? ink : Color.primary)
        .lineLimit(1).minimumScaleFactor(0.74)
        .widgetURL(family == .systemMedium ? nil : addURL)
        .containerBackground(for: .widget) { Color.conversation }
    }

    private var date: some View {
        Text(day.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            .textCase(.uppercase)
            .font(.system(.caption2, design: .monospaced, weight: .medium))
            .tracking(0.5)
    }

    private var newExpense: some View {
        Label {
            Text("Expense")
        } icon: {
            Image(systemName: "plus").font(.callout).foregroundStyle(Color.accentColor).widgetAccentable()
        }
        .font(.system(.headline, design: .serif, weight: .medium))
        .accessibilityLabel("New expense")
    }

    private var quickEntry: some View {
        VStack(alignment: .leading, spacing: 0) {
            date
            Sundial(day: PurchaseDay.key(day.date))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            newExpense
        }
        .padding(14)
        .accessibilityElement(children: .combine)
    }

    private var daybook: some View {
        VStack(spacing: 0) {
            Link(destination: URL(string: "sumrise://today")!) {
                VStack(alignment: .leading, spacing: 3) {
                    (Text("Sumrise").italic() + Text(".").foregroundColor(Color.accentColor))
                        .font(.system(.title2, design: .serif, weight: .medium))
                    date
                }
                .padding(.horizontal, 16).padding(.top, 13)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(alignment: .trailing) {
                    if renderingMode == .fullColor {
                        GeometryReader { geometry in
                            Image("Rakaposhi").resizable().scaledToFit()
                                .frame(width: geometry.size.width * 0.83, height: geometry.size.height, alignment: .bottomTrailing)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .accessibilityHidden(true)
                        }
                    } else {
                        Sundial(day: PurchaseDay.key(day.date)).padding(6)
                    }
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Today’s spending")
            Divider()
            HStack(spacing: 0) {
                Link(destination: addURL) {
                    newExpense.frame(maxWidth: .infinity, minHeight: 48)
                }
                Divider().frame(height: 21)
                Link(destination: URL(string: "sumrise://ask")!) {
                    Text("Ask").font(.system(.headline, design: .serif, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .accessibilityLabel("Ask about spending")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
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
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}
